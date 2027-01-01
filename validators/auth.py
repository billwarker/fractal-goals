"""Auth, admin, and user validation schemas. Split from validators.py (audit P1-8).

Re-exported by the validators package __init__, so existing
`from validators import <Schema>` imports keep working.
"""
from datetime import date
from typing import Optional, List, Any, Dict, Literal
import re
from pydantic import BaseModel, Field, field_validator, model_validator, ConfigDict

from account_tiers import ACCOUNT_TIER_PATTERN, DEFAULT_ACCOUNT_TIER
from .core import sanitize_string, sanitize_note_content

def validate_strong_password(v: str) -> str:
    """Shared validator for password strength requirements."""
    if not re.search(r'[A-Z]', v):
        raise ValueError('Must contain at least one uppercase letter')
    if not re.search(r'[0-9]', v):
        raise ValueError('Must contain at least one digit')
    return v

class UserSignupSchema(BaseModel):
    """Schema for user registration."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    username: str = Field(..., min_length=3, max_length=80)
    email: str = Field(..., pattern=r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')
    password: str = Field(..., min_length=8)
    invite_key: str = Field(..., min_length=8, max_length=128)

    # Consent evidence. The checkbox covers the 16+ age attestation as well as
    # the two documents, so a missing or false value must fail the request
    # rather than default to accepted.
    accepted_terms: bool = Field(...)
    terms_version: str = Field(..., min_length=1, max_length=16)
    privacy_version: str = Field(..., min_length=1, max_length=16)

    @field_validator('accepted_terms')
    @classmethod
    def require_acceptance(cls, v: bool) -> bool:
        if v is not True:
            raise ValueError('You must accept the Terms of Service and Privacy Policy')
        return v

    @field_validator('username')
    @classmethod
    def sanitize_username(cls, v: str) -> str:
        return sanitize_string(v)

    @field_validator('password')
    @classmethod
    def validate_password_strength(cls, v: str) -> str:
        return validate_strong_password(v)


class LegalAcceptanceSchema(BaseModel):
    """Acceptance of the currently published legal documents."""
    model_config = ConfigDict(str_strip_whitespace=True)

    accepted_terms: bool = Field(...)
    terms_version: str = Field(..., min_length=1, max_length=16)
    privacy_version: str = Field(..., min_length=1, max_length=16)

    @field_validator('accepted_terms')
    @classmethod
    def require_acceptance(cls, value: bool) -> bool:
        if value is not True:
            raise ValueError('You must accept the Terms of Service and Privacy Policy')
        return value


class UserLoginSchema(BaseModel):
    """Schema for user login."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    username_or_email: str = Field(..., min_length=3)
    password: str = Field(..., min_length=1)
    remember_me: bool = False


class DeviceSignInSchema(BaseModel):
    """A native app signing in; the password is exchanged for a device session."""
    model_config = ConfigDict(str_strip_whitespace=True)

    username_or_email: str = Field(..., min_length=3)
    password: str = Field(..., min_length=1)
    platform: str = Field(..., pattern=r'^(ios|macos)$')
    device_name: str = Field(..., min_length=1, max_length=80)

    @field_validator('device_name')
    @classmethod
    def sanitize_device_name(cls, v: str) -> str:
        return sanitize_string(v)


class DeviceRefreshSchema(BaseModel):
    refresh_token: str = Field(..., min_length=20, max_length=200)


class PasswordForgotSchema(BaseModel):
    """Schema for requesting a password reset email."""
    model_config = ConfigDict(str_strip_whitespace=True)

    email: str = Field(..., pattern=r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')

    @field_validator('email')
    @classmethod
    def normalize_email(cls, v: str) -> str:
        return sanitize_string(v).lower()


class PasswordResetSchema(BaseModel):
    """Schema for completing a password reset."""
    model_config = ConfigDict(str_strip_whitespace=True)

    token: str = Field(..., min_length=20, max_length=512)
    new_password: str = Field(..., min_length=8)

    @field_validator('new_password')
    @classmethod
    def validate_password_strength(cls, v: str) -> str:
        return validate_strong_password(v)


class BillingCheckoutSchema(BaseModel):
    """Which billing interval to buy; the server picks the price."""
    interval: Literal['month', 'year']


class BetaSignupRequestSchema(BaseModel):
    """Schema for public private-beta access requests."""
    model_config = ConfigDict(str_strip_whitespace=True)

    name: Optional[str] = Field(None, min_length=2, max_length=120)
    email: str = Field(..., pattern=r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')
    use_case: Optional[str] = Field(None, min_length=2, max_length=280)
    note: Optional[str] = Field(None, max_length=1000)
    # Where the visitor came from ('utm:<source>', 'demo', 'landing'); kept on first request.
    source: Optional[str] = Field(None, max_length=80, pattern=r'^[a-z0-9_.:-]+$')

    @field_validator('name', 'use_case')
    @classmethod
    def sanitize_optional_text(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return None
        return sanitize_string(v)

    @field_validator('email')
    @classmethod
    def normalize_email(cls, v: str) -> str:
        return sanitize_string(v).lower()

    @field_validator('note')
    @classmethod
    def sanitize_optional_note(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        cleaned = sanitize_note_content(v)
        return cleaned or None


class AdminBetaSignupStatusSchema(BaseModel):
    """Admin update for a beta signup request's triage status."""
    model_config = ConfigDict(str_strip_whitespace=True)

    status: str = Field(..., pattern=r'^(new|invited|dismissed)$')


class AdminUserCreateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    username: str = Field(..., min_length=3, max_length=80)
    email: str = Field(..., pattern=r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')
    password: Optional[str] = Field(None, min_length=8)
    role: Optional[str] = Field('user', pattern=r'^(user|admin)$')
    membership_tier: Optional[str] = Field(DEFAULT_ACCOUNT_TIER, pattern=ACCOUNT_TIER_PATTERN)
    storage_limit_bytes: Optional[int] = Field(104857600, ge=0)

    @field_validator('username')
    @classmethod
    def sanitize_username(cls, v: str) -> str:
        return sanitize_string(v)

    @field_validator('password')
    @classmethod
    def validate_password_strength(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        return validate_strong_password(v)


class AdminUserUpdateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    role: Optional[str] = Field(None, pattern=r'^(user|admin)$')
    is_active: Optional[bool] = None
    membership_tier: Optional[str] = Field(None, pattern=ACCOUNT_TIER_PATTERN)
    quota_overrides: Optional[Dict[str, int]] = None
    storage_limit_bytes: Optional[int] = Field(None, ge=0)

    @field_validator('quota_overrides')
    @classmethod
    def validate_quota_overrides(cls, v: Optional[Dict[str, int]]) -> Optional[Dict[str, int]]:
        if v is None:
            return v
        if any(value < 0 for value in v.values()):
            raise ValueError('Quota override values must be non-negative')
        return v


class AdminUserRoleUpdateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    role: str = Field(..., pattern=r'^(user|admin)$')


class AdminSupportSessionCreateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    user_id: str = Field(..., min_length=1, max_length=64)
    mode: str = Field(..., pattern=r'^(read_only|read_write)$')
    root_id: str | None = Field(default=None, max_length=64)


class AdminUserStatusUpdateSchema(BaseModel):
    is_active: bool


class AdminUserTierUpdateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    membership_tier: str = Field(..., pattern=ACCOUNT_TIER_PATTERN)


class AdminUserQuotaUpdateSchema(BaseModel):
    quota_overrides: Optional[Dict[str, int]] = None
    storage_limit_bytes: Optional[int] = Field(None, ge=0)

    @field_validator('quota_overrides')
    @classmethod
    def validate_quota_overrides(cls, v: Optional[Dict[str, int]]) -> Optional[Dict[str, int]]:
        if v is None:
            return v
        if any(value < 0 for value in v.values()):
            raise ValueError('Quota override values must be non-negative')
        return v


class AdminUserForcePasswordChangeSchema(BaseModel):
    force_password_change: bool = True


class AdminUsageRetentionSchema(BaseModel):
    """Days of exported product and web events Postgres keeps (clamped to 30–180)."""
    live_days: int = Field(..., ge=1, le=100000)


class AdminTierQuotaUpdateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    tier: str = Field(..., pattern=ACCOUNT_TIER_PATTERN)
    limits: Dict[str, int]
    storage_limit_bytes: int = Field(..., ge=0)
    apply_existing_users: bool = False

    @field_validator('limits')
    @classmethod
    def validate_limits(cls, v: Dict[str, int]) -> Dict[str, int]:
        if any(value < 0 for value in v.values()):
            raise ValueError('Quota limit values must be non-negative')
        return v


class AdminFeatureFlagsUpdateSchema(BaseModel):
    flags: Dict[str, bool]


class LandingExampleTourSchema(BaseModel):
    """The tour's optional featured picks, by source id (publishing maps them onto the snapshot)."""
    model_config = ConfigDict(str_strip_whitespace=True)

    session_id: Optional[str] = Field(None, max_length=120)
    program_id: Optional[str] = Field(None, max_length=120)

    @field_validator('session_id', 'program_id')
    @classmethod
    def sanitize_tour_id(cls, v: Optional[str]) -> Optional[str]:
        return sanitize_string(v) if v else None


class LandingExampleSelectionSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    root_id: str = Field(..., min_length=1, max_length=120)
    label: str = Field(..., min_length=1, max_length=120)
    sort_order: int = Field(..., ge=0, le=1000)
    tour: Optional[LandingExampleTourSchema] = None

    @field_validator('root_id', 'label')
    @classmethod
    def sanitize_landing_example_text(cls, v: str) -> str:
        return sanitize_string(v)


class AdminLandingExamplesUpdateSchema(BaseModel):
    examples: List[LandingExampleSelectionSchema] = Field(default_factory=list, max_length=12)

    @field_validator('examples')
    @classmethod
    def validate_unique_landing_example_roots(
        cls,
        v: List[LandingExampleSelectionSchema],
    ) -> List[LandingExampleSelectionSchema]:
        root_ids = [item.root_id for item in v]
        if len(root_ids) != len(set(root_ids)):
            raise ValueError('Landing example root ids must be unique')
        return v


class AdminInviteKeyCreateSchema(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    email: Optional[str] = Field(None, pattern=r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')
    label: Optional[str] = Field(None, max_length=255)
    expires_at: Optional[str] = None

    @field_validator('email', mode='before')
    @classmethod
    def normalize_email(cls, v: Any) -> Any:
        if v is None:
            return None
        if isinstance(v, str):
            cleaned = sanitize_string(v).strip().lower()
            return cleaned or None
        return v

    @field_validator('label')
    @classmethod
    def sanitize_label(cls, v: Optional[str]) -> Optional[str]:
        if not v:
            return None
        return sanitize_string(v) or None


class AppearancePreferenceSchema(BaseModel):
    """Theme preference, mirrored by client/src/utils/themeSchedule.js.

    Schedule times are device-local "HH:MM": dark from `darkFrom` until `lightFrom`.
    """
    model_config = ConfigDict(extra='forbid')

    mode: Literal['system', 'light', 'dark', 'schedule']
    darkFrom: str = Field('20:00', pattern=r'^([01]\d|2[0-3]):[0-5]\d$')
    lightFrom: str = Field('07:00', pattern=r'^([01]\d|2[0-3]):[0-5]\d$')


class FlowTreeViewSettingsSchema(BaseModel):
    """The Goals page tree filters, mirrored by client/src/hooks/useFlowTreePreferences.js."""
    model_config = ConfigDict(extra='forbid', strict=True)

    fadeInactiveBranches: Optional[bool] = None
    hideInactiveGoals: Optional[bool] = None
    hideCompletedGoals: Optional[bool] = None
    showMetricsOverlay: Optional[bool] = None
    semanticZoom: Optional[bool] = None
    hoverSpotlight: Optional[bool] = None
    showLevelGuides: Optional[bool] = None
    showTimeSplit: Optional[bool] = None
    timeSplitAllTime: Optional[bool] = None
    showEffortHeatmap: Optional[bool] = None


class FlowTreeViewPreferenceSchema(BaseModel):
    """One fractal's Goals page view and filters; a published demo opens on its owner's."""
    model_config = ConfigDict(extra='forbid')

    goalsViewMode: Optional[Literal['tree', 'hierarchy', 'radial']] = None
    scopedProgramId: Optional[str] = Field(None, max_length=64)
    viewSettings: FlowTreeViewSettingsSchema = Field(default_factory=FlowTreeViewSettingsSchema)


class UserPreferencesUpdateSchema(BaseModel):
    """Schema for updating user preferences."""
    preferences: Dict[str, Any] = Field(...)

    @field_validator('preferences')
    @classmethod
    def validate_appearance(cls, v: Dict[str, Any]) -> Dict[str, Any]:
        # Other keys stay free-form; appearance is read before first paint, so it must be well formed.
        if 'appearance' in v:
            v = {**v, 'appearance': AppearancePreferenceSchema.model_validate(v['appearance']).model_dump()}
        # Keyed by root id and merged per fractal (UserService.update_preferences); a demo publish reads them.
        if 'flowtree_views' in v:
            views = v['flowtree_views']
            if not isinstance(views, dict) or len(views) > 200:
                raise ValueError('flowtree_views must map at most 200 fractal ids to views')
            v = {**v, 'flowtree_views': {
                str(root_id)[:64]: FlowTreeViewPreferenceSchema.model_validate(view).model_dump(exclude_none=True)
                for root_id, view in views.items()
            }}
        return v


class OnboardingStateUpdateSchema(BaseModel):
    """Concurrency-safe update for user-controlled onboarding presentation state."""
    model_config = ConfigDict(str_strip_whitespace=True)

    revision: int = Field(..., ge=0)
    root_id: Optional[str] = Field(None, max_length=64)
    status: Optional[str] = Field(None, pattern=r'^(active|dismissed|completed)$')
    hints_dismissed: Optional[List[str]] = Field(None, max_length=64)
    visited: Optional[List[str]] = Field(None, max_length=16)
    restart: bool = False

    @field_validator('hints_dismissed', 'visited')
    @classmethod
    def clean_onboarding_keys(cls, values: Optional[List[str]]) -> Optional[List[str]]:
        if values is None:
            return None
        cleaned = [sanitize_string(value) for value in values if value and value.strip()]
        return list(dict.fromkeys(cleaned))


class UserPasswordUpdateSchema(BaseModel):
    """Schema for updating password."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    current_password: str = Field(..., min_length=1)
    new_password: str = Field(..., min_length=8)

    @field_validator('new_password')
    @classmethod
    def validate_password_strength(cls, v: str) -> str:
        return validate_strong_password(v)


class UserEmailUpdateSchema(BaseModel):
    """Schema for updating email."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    email: str = Field(..., pattern=r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$')
    password: str = Field(..., min_length=1)  # Require password to change email

    @field_validator('email')
    @classmethod
    def normalize_email(cls, v: str) -> str:
        return sanitize_string(v).lower()


class UserUsernameUpdateSchema(BaseModel):
    """Schema for updating username."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    username: str = Field(..., min_length=3, max_length=80)
    password: str = Field(..., min_length=1)  # Require password to change username
    
    @field_validator('username')
    @classmethod
    def sanitize_username(cls, v: str) -> str:
        return sanitize_string(v)

class UserDeleteSchema(BaseModel):
    """Schema for deleting account."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    password: str = Field(..., min_length=1)  # Require password to delete account
    confirmation: str = Field(..., pattern=r'^DELETE$')


class UserExportSchema(BaseModel):
    """Password confirmation for a sensitive account-data export."""
    model_config = ConfigDict(str_strip_whitespace=True)

    password: str = Field(..., min_length=1)
