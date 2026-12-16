import datetime
import hashlib
import logging
import secrets
from urllib.parse import quote

import jwt

from account_tiers import DEFAULT_ACCOUNT_TIER
from config import config
from models import BetaSignupRequest, EmailDeliveryEvent, PasswordResetToken, User, UserDevice, utc_now
from services.account_flags import clear_force_password_change, revoke_user_sessions
from services.email_service import EmailSendError, EmailService
from services.ops_log import log_ops_event
from services.email_templates import render_password_changed_email, render_password_reset_email
from services.serializers import serialize_user
from services.admin_service import AdminService
from services.quota_service import DEFAULT_STORAGE_LIMIT_BYTES, QuotaService
from services.service_types import JsonDict, ServiceResult
from services.demo_account_service import DEMO_ACCOUNT_ROLE
from sqlalchemy import func
from sqlalchemy.exc import SQLAlchemyError

logger = logging.getLogger(__name__)

SESSION_TOKEN_AUDIENCE = "fractal:session"
# Lets an <img> or <video> load one user's media where no cookie can: read-only, media routes only.
MEDIA_TOKEN_AUDIENCE = "fractal:media"
MEDIA_TOKEN_TTL = datetime.timedelta(hours=1)


class AuthService:
    def __init__(self, db_session):
        self.db_session = db_session

    @staticmethod
    def issue_token(
        user: User,
        *,
        remember_me: bool = False,
        auth_time: int | None = None,
        issued_at: datetime.datetime | None = None,
        device_id: str | None = None,
    ) -> str:
        """Issue a session token bound to the user's current session version.

        ``auth_time`` is the original login instant and is carried unchanged
        through refreshes so a session cannot outlive SESSION_MAX_LIFETIME_DAYS.
        """
        now = issued_at or datetime.datetime.now(datetime.timezone.utc)
        lifetime = datetime.timedelta(hours=config.JWT_EXPIRATION_HOURS)
        if device_id:
            # Device sessions renew with their own refresh token, so their access token is short.
            lifetime = datetime.timedelta(minutes=config.DEVICE_ACCESS_TOKEN_MINUTES)
        return jwt.encode({
            'aud': SESSION_TOKEN_AUDIENCE,
            'user_id': user.id,
            'sv': user.session_version or 0,
            'remember_me': bool(remember_me),
            'iat': now,
            'auth_time': int(now.timestamp()) if auth_time is None else int(auth_time),
            'exp': now + lifetime,
            **({'did': device_id} if device_id else {}),
        }, config.JWT_SECRET_KEY, algorithm="HS256")

    @staticmethod
    def issue_media_token(user: User, session_token: str) -> str:
        """Bound to the session that asked: revoking its device or the account's sessions ends it too."""
        claims = AuthService._decode_session_token(session_token, verify_exp=False)
        now = datetime.datetime.now(datetime.timezone.utc)
        return jwt.encode({
            'aud': MEDIA_TOKEN_AUDIENCE,
            'user_id': user.id,
            'sv': claims['sv'],
            'auth_time': claims['auth_time'],
            'iat': now,
            'exp': now + MEDIA_TOKEN_TTL,
            **({'did': claims['did']} if claims.get('did') else {}),
        }, config.JWT_SECRET_KEY, algorithm="HS256")

    @staticmethod
    def _decode_session_token(
        token: str, *, verify_exp: bool = True, audience: str = SESSION_TOKEN_AUDIENCE,
    ) -> JsonDict:
        return jwt.decode(
            token,
            config.JWT_SECRET_KEY,
            algorithms=["HS256"],
            audience=audience,
            options={"verify_exp": verify_exp, "require": ["exp", "user_id", "sv", "auth_time"]},
        )

    @staticmethod
    def _session_is_current(user: User, claims: JsonDict) -> bool:
        return claims.get('sv') == (user.session_version or 0)

    def _device_is_active(self, device_id, user_id) -> bool:
        device = self.db_session.get(UserDevice, device_id)
        return device is not None and device.user_id == user_id and device.revoked_at is None

    def _find_user_for_login(self, username_or_email: str):
        identifier = username_or_email.strip()
        lowered = identifier.lower()
        exact = self.db_session.query(User).filter(
            (User.username == identifier) |
            (func.lower(User.email) == lowered)
        ).first()
        if exact:
            return exact
        # Fall back to case-insensitive username match (e.g., mobile auto-capitalization at signup).
        # If multiple legacy accounts differ only by username casing, do not guess between them.
        ci_matches = self.db_session.query(User).filter(
            func.lower(User.username) == lowered
        ).limit(2).all()
        if len(ci_matches) == 1:
            return ci_matches[0]
        return None

    @staticmethod
    def _hash_token(raw_token: str) -> str:
        return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()

    @staticmethod
    def _public_password_reset_response() -> JsonDict:
        return {"message": "If that email belongs to an active account, a reset link has been sent."}

    @staticmethod
    def _as_aware_utc(value):
        if value is None:
            return None
        if value.tzinfo is None:
            return value.replace(tzinfo=datetime.timezone.utc)
        return value.astimezone(datetime.timezone.utc)

    def get_current_user_for_token(
        self, token: str, *, audience: str = SESSION_TOKEN_AUDIENCE,
    ) -> ServiceResult[User]:
        try:
            data = self._decode_session_token(token, audience=audience)
        except jwt.ExpiredSignatureError:
            return None, 'Token has expired', 401
        except jwt.InvalidTokenError:
            return None, 'Invalid token', 401

        current_user = self.db_session.query(User).filter_by(id=data['user_id']).first()
        if not current_user:
            return None, 'User not found', 401
        if not current_user.is_active:
            return None, 'User account is suspended', 403
        if not self._session_is_current(current_user, data):
            return None, 'Session has been revoked', 401
        if data.get('did') and not self._device_is_active(data['did'], current_user.id):
            return None, 'Session has been revoked', 401

        logger.debug("Resolved auth token for user_id=%s", current_user.id)
        self.db_session.expunge(current_user)
        return current_user, None, 200

    def signup(self, data) -> ServiceResult[JsonDict]:
        if (
            data.get('terms_version') != config.TERMS_VERSION
            or data.get('privacy_version') != config.PRIVACY_VERSION
        ):
            return None, "Legal documents have changed; reload and review the current versions", 409

        invite, invite_error, invite_status = AdminService(self.db_session).validate_invite_key(data.get('invite_key', ''))
        if invite_error:
            return None, invite_error, invite_status

        email = data['email'].lower()
        if invite.assigned_email and invite.assigned_email != email:
            return None, "Invite key is assigned to a different email", 400

        beta_signup = self.db_session.query(BetaSignupRequest).filter_by(invite_key_id=invite.id).first()
        if not invite.assigned_email and beta_signup and beta_signup.email != email:
            return None, "Invite key is assigned to a different email", 400

        existing_user = self.db_session.query(User).filter(
            (func.lower(User.username) == data['username'].lower()) |
            (func.lower(User.email) == email)
        ).first()
        if existing_user:
            return None, "Username or email already exists", 400

        # One timestamp for both documents: they are accepted by a single
        # checkbox, so recording them as simultaneous is what actually happened.
        accepted_at = utc_now()
        new_user = User(
            username=data['username'],
            email=email,
            storage_limit_bytes=(
                QuotaService(self.db_session).get_tier_storage_limit_bytes(DEFAULT_ACCOUNT_TIER)
                or DEFAULT_STORAGE_LIMIT_BYTES
            ),
            terms_accepted_version=config.TERMS_VERSION,
            terms_accepted_at=accepted_at,
            privacy_accepted_version=config.PRIVACY_VERSION,
            privacy_accepted_at=accepted_at,
            acquisition_source=(beta_signup.source if beta_signup else None) or 'invite',
        )
        new_user.set_password(data['password'])

        self.db_session.add(new_user)
        self.db_session.flush()
        if not AdminService(self.db_session).consume_invite_key(invite, str(new_user.id)):
            self.db_session.rollback()
            return None, "Invite key is no longer available", 400
        self.db_session.commit()
        self.db_session.refresh(new_user)
        logger.info("Signed up user_id=%s", new_user.id)
        return serialize_user(new_user), None, 201

    def accept_legal_documents(self, user_id: str, data) -> ServiceResult[JsonDict]:
        if (
            data.get('terms_version') != config.TERMS_VERSION
            or data.get('privacy_version') != config.PRIVACY_VERSION
        ):
            return None, "Legal documents have changed; reload and review the current versions", 409

        user = self.db_session.get(User, user_id)
        if not user:
            return None, "User not found", 404
        accepted_at = utc_now()
        user.terms_accepted_version = config.TERMS_VERSION
        user.terms_accepted_at = accepted_at
        user.privacy_accepted_version = config.PRIVACY_VERSION
        user.privacy_accepted_at = accepted_at
        self.db_session.commit()
        self.db_session.refresh(user)
        return serialize_user(user), None, 200

    def forgot_password(self, data) -> ServiceResult[JsonDict]:
        email = data["email"].lower()
        user = self.db_session.query(User).filter(User.email == email, User.is_active.is_(True)).first()
        if not user:
            return self._public_password_reset_response(), None, 200

        now = utc_now()
        latest_reset_token = self.db_session.query(PasswordResetToken).filter(
            PasswordResetToken.user_id == user.id,
        ).order_by(PasswordResetToken.created_at.desc()).first()
        latest_created_at = self._as_aware_utc(latest_reset_token.created_at) if latest_reset_token else None
        cooldown_until = (
            latest_created_at + datetime.timedelta(minutes=config.PASSWORD_RESET_EMAIL_COOLDOWN_MINUTES)
            if latest_created_at else None
        )
        if cooldown_until and cooldown_until > now:
            logger.info("Password reset email cooldown active for user_id=%s", user.id)
            return self._public_password_reset_response(), None, 200

        raw_token = secrets.token_urlsafe(48)
        reset_token = PasswordResetToken(
            user_id=user.id,
            token_hash=self._hash_token(raw_token),
            expires_at=now + datetime.timedelta(minutes=config.PASSWORD_RESET_TOKEN_TTL_MINUTES),
        )
        self.db_session.query(PasswordResetToken).filter(
            PasswordResetToken.user_id == user.id,
            PasswordResetToken.used_at.is_(None),
        ).update({"used_at": now}, synchronize_session=False)
        self.db_session.add(reset_token)
        self.db_session.flush()

        reset_url = f"{config.APP_BASE_URL.rstrip('/')}/reset-password?token={quote(raw_token)}"
        rendered = render_password_reset_email(reset_url)
        try:
            EmailService(self.db_session).send_email(
                to=user.email,
                subject=rendered["subject"],
                html=rendered["html"],
                text=rendered["text"],
                template_key="password_reset",
                entity_type="password_reset_token",
                entity_id=reset_token.id,
                recipient_user_id=user.id,
                idempotency_key=f"password-reset:{reset_token.id}",
            )
        except EmailSendError as exc:
            self.db_session.rollback()
            self.db_session.add(EmailDeliveryEvent(
                provider=config.EMAIL_PROVIDER or 'disabled',
                template_key="password_reset",
                entity_type="user",
                entity_id=user.id,
                recipient_user_id=user.id,
                status="failed",
                error_summary=str(exc)[:500],
            ))
            self.db_session.commit()
            logger.error("Password reset email failed for user_id=%s", user.id)
            return self._public_password_reset_response(), None, 200

        self.db_session.commit()
        logger.info("Password reset requested for user_id=%s", user.id)
        log_ops_event("auth.password_reset_requested", user_id=user.id)
        return self._public_password_reset_response(), None, 200

    def reset_password(self, data) -> ServiceResult[JsonDict]:
        token_hash = self._hash_token(data["token"])
        now = utc_now()
        # Claim the token with one conditional UPDATE before changing anything. A
        # concurrent reset blocks on the row lock, then sees used_at set and claims
        # nothing, so a token can change the password at most once.
        claimed = self.db_session.query(PasswordResetToken).filter(
            PasswordResetToken.token_hash == token_hash,
            PasswordResetToken.used_at.is_(None),
        ).update({"used_at": now}, synchronize_session=False)
        if claimed != 1:
            self.db_session.rollback()
            return None, "Invalid or expired reset token", 400
        reset_token = self.db_session.query(PasswordResetToken).filter_by(token_hash=token_hash).one()

        expires_at = reset_token.expires_at
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=datetime.timezone.utc)
        if expires_at < now:
            self.db_session.commit()  # Keep the expired token spent.
            return None, "Invalid or expired reset token", 400

        user = self.db_session.get(User, reset_token.user_id)
        if not user or not user.is_active:
            self.db_session.rollback()
            return None, "Invalid or expired reset token", 400

        user.set_password(data["new_password"])
        user.failed_login_count = 0
        user.locked_until = None
        clear_force_password_change(user)
        revoke_user_sessions(user)
        self.db_session.commit()
        logger.info("Password reset completed for user_id=%s", user.id)
        log_ops_event("auth.password_reset_completed", user_id=user.id)
        self._send_password_changed_notice(user)
        return {"message": "Password reset successfully. Please log in with your new password."}, None, 200

    def reissue_current_session(self, user_id: str, previous_token: str) -> ServiceResult[JsonDict]:
        """Keep the acting device signed in after a credential change revoked every session.

        The replacement starts a new absolute lifetime because the user just
        re-proved their password; ``remember_me`` carries over from the old token.
        """
        user = self.db_session.get(User, user_id)
        if not user:
            return None, 'User not found', 404
        try:
            claims = self._decode_session_token(previous_token, verify_exp=False)
        except jwt.InvalidTokenError:
            claims = {}
        remember_me = bool(claims.get('remember_me'))
        device_id = claims.get('did')
        if device_id and self._device_is_active(device_id, user_id):
            device = self.db_session.get(UserDevice, device_id)
            device.session_version = user.session_version
            self.db_session.commit()
        return {
            'token': self.issue_token(user, remember_me=remember_me, device_id=device_id),
            'remember_me': remember_me,
            'device_session': bool(device_id),
        }, None, 200

    def revoke_all_sessions(self, user_id: str) -> ServiceResult[JsonDict]:
        user = self.db_session.get(User, user_id)
        if not user:
            return None, 'User not found', 404
        revoke_user_sessions(user)
        self.db_session.commit()
        logger.info("Revoked all sessions for user_id=%s", user.id)
        log_ops_event("auth.sessions_revoked", user_id=user.id)
        return {"message": "Signed out of all devices"}, None, 200

    def _send_password_changed_notice(self, user):
        """Best-effort security notification; must never fail the reset."""
        if (config.EMAIL_PROVIDER or 'disabled') == 'disabled':
            return
        rendered = render_password_changed_email()
        try:
            EmailService(self.db_session).send_email(
                to=user.email,
                subject=rendered["subject"],
                html=rendered["html"],
                text=rendered["text"],
                template_key="password_changed_notice",
                entity_type="user",
                entity_id=user.id,
                recipient_user_id=user.id,
            )
            self.db_session.commit()
        except EmailSendError:
            # send_email already marked the delivery event failed; keep it.
            self.db_session.commit()
            logger.warning("Password changed notice email failed for user_id=%s", user.id)
        except SQLAlchemyError:
            self.db_session.rollback()
            logger.exception("Password changed notice email errored for user_id=%s", user.id)

    def refresh_token(self, token: str) -> ServiceResult[JsonDict]:
        try:
            data = self._decode_session_token(token, verify_exp=False)
            if data.get('did'):
                # Only the device's rotating refresh token renews it (services/device_auth_service.py).
                return None, 'Invalid token', 401
            now = datetime.datetime.now(datetime.timezone.utc)
            exp_time = datetime.datetime.fromtimestamp(data['exp'], tz=datetime.timezone.utc)
            refresh_window = datetime.timedelta(days=config.JWT_REFRESH_WINDOW_DAYS)
            if now > (exp_time + refresh_window):
                return None, 'Refresh window expired. Please log in again.', 401

            auth_time = datetime.datetime.fromtimestamp(data['auth_time'], tz=datetime.timezone.utc)
            if now > auth_time + datetime.timedelta(days=config.SESSION_MAX_LIFETIME_DAYS):
                return None, 'Session expired. Please log in again.', 401
        except jwt.InvalidTokenError:
            return None, 'Invalid token', 401
        except (TypeError, ValueError, OverflowError, OSError):
            return None, 'Invalid token', 401

        user = self.db_session.query(User).filter_by(id=data['user_id']).first()
        if not user or not user.is_active:
            return None, 'User account is suspended', 403
        if not self._session_is_current(user, data):
            return None, 'Session has been revoked', 401

        logger.info("Refreshed auth token for user_id=%s", user.id)
        return {
            'token': self.issue_token(
                user,
                remember_me=bool(data.get('remember_me')),
                auth_time=data['auth_time'],
            ),
            'remember_me': bool(data.get('remember_me')),
            'user': serialize_user(user),
        }, None, 200

    def login(self, data) -> ServiceResult[JsonDict]:
        user = self._find_user_for_login(data['username_or_email'])
        if not user:
            logger.warning("Failed login: unknown identifier=%s", data['username_or_email'])
            log_ops_event("auth.login_failed", level="warning", reason="unknown_user")
            return None, "Invalid username or password", 401

        if user.role == DEMO_ACCOUNT_ROLE:
            # The demo account owns the live demo's snapshots; nobody signs in to it.
            log_ops_event("auth.login_failed", level="warning", reason="demo_account")
            return None, "Invalid username or password", 401

        if not user.is_active:
            logger.warning("Rejected login for disabled user_id=%s", user.id)
            log_ops_event("auth.login_failed", level="warning", reason="disabled", user_id=user.id)
            return None, "User account is suspended", 403

        if user.locked_until:
            now = datetime.datetime.now(datetime.timezone.utc)
            locked_until = user.locked_until
            if locked_until.tzinfo is None:
                locked_until = locked_until.replace(tzinfo=datetime.timezone.utc)
            if locked_until > now:
                minutes_left = int((locked_until - now).total_seconds() / 60) + 1
                logger.warning("Rejected login for locked user_id=%s", user.id)
                log_ops_event("auth.login_failed", level="warning", reason="locked", user_id=user.id)
                return None, f"Account temporarily locked. Try again in {minutes_left} minutes.", 403

        if not user.check_password(data['password']):
            user.failed_login_count = (user.failed_login_count or 0) + 1
            if user.failed_login_count >= 5:
                user.locked_until = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=15)
            self.db_session.commit()
            logger.warning(
                "Failed login for user_id=%s failed_count=%s locked_until=%s",
                user.id,
                user.failed_login_count,
                user.locked_until,
            )
            log_ops_event(
                "auth.login_failed",
                level="warning",
                reason="bad_password",
                user_id=user.id,
                failed_count=user.failed_login_count,
            )
            return None, "Invalid username or password", 401

        user.failed_login_count = 0
        user.locked_until = None
        user.last_login_at = datetime.datetime.now(datetime.timezone.utc)
        self.db_session.commit()
        logger.info("Logged in user_id=%s", user.id)

        return {
            'token': self.issue_token(user, remember_me=bool(data.get('remember_me'))),
            'remember_me': bool(data.get('remember_me')),
            'user': serialize_user(user),
        }, None, 200
