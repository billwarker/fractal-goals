"""
Configuration module for Fractal Goals application.
Loads environment-specific settings from .env files.
"""

import os
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse
from dotenv import load_dotenv

# Determine the base directory (project root)
BASE_DIR = Path(__file__).resolve().parent

# Determine which environment to load
# Priority: ENV environment variable > FLASK_ENV > default to development
ENV = os.getenv('ENV', os.getenv('FLASK_ENV', 'development'))

# Load the appropriate .env file
env_file = BASE_DIR / f'.env.{ENV}'
if env_file.exists():
    load_dotenv(env_file)
    print(f"✓ Loaded environment config: {env_file}")
else:
    # Fallback to .env if exists
    default_env = BASE_DIR / '.env'
    if default_env.exists():
        load_dotenv(default_env)
        print(f"✓ Loaded default environment config: {default_env}")
    else:
        print(f"⚠ No environment file found. Using defaults.")


class Config:
    """Base configuration class with environment variables."""
    
    # Application Environment
    ENV = os.getenv('ENV', os.getenv('FLASK_ENV', 'development'))
    DEBUG = os.getenv('FLASK_DEBUG', 'True').lower() in ('true', '1', 'yes')
    
    # Flask Server
    HOST = os.getenv('FLASK_HOST', '0.0.0.0')
    PORT = int(os.getenv('FLASK_PORT', '8001'))
    MAX_CONTENT_LENGTH = int(os.getenv('MAX_CONTENT_LENGTH', str(2 * 1024 * 1024)))
    SLOW_REQUEST_THRESHOLD_MS = int(os.getenv('SLOW_REQUEST_THRESHOLD_MS', '750'))

    # Optional Meta/Instagram oEmbed access token. When set, the notes oEmbed
    # proxy returns official Instagram embed HTML; when unset, the frontend
    # falls back to the plain /embed iframe. See services/oembed_service.py.
    INSTAGRAM_OEMBED_TOKEN = os.getenv('INSTAGRAM_OEMBED_TOKEN', None)

    # External media stays disabled until credentials and an independent encryption key exist.
    # Comma-separated Fernet keys: first encrypts; remaining keys decrypt during rotation.
    STORAGE_ENCRYPTION_KEYS = os.getenv('STORAGE_ENCRYPTION_KEYS', '')
    GOOGLE_DRIVE_CLIENT_ID = os.getenv('GOOGLE_DRIVE_CLIENT_ID', '')
    GOOGLE_DRIVE_CLIENT_SECRET = os.getenv('GOOGLE_DRIVE_CLIENT_SECRET', '')
    GOOGLE_PICKER_API_KEY = os.getenv('GOOGLE_PICKER_API_KEY', '')
    GOOGLE_PICKER_APP_ID = os.getenv('GOOGLE_PICKER_APP_ID', '')
    DROPBOX_CLIENT_ID = os.getenv('DROPBOX_CLIENT_ID', '')
    DROPBOX_CLIENT_SECRET = os.getenv('DROPBOX_CLIENT_SECRET', '')
    # The Dropbox app's folder name under Apps/ (the app's name), for links to files in Dropbox.
    DROPBOX_APP_FOLDER = os.getenv('DROPBOX_APP_FOLDER', 'Fractal Goals')
    STORAGE_MAX_FILE_BYTES = max(1, min(500 * 1024 * 1024, int(os.getenv('STORAGE_MAX_FILE_BYTES', str(100 * 1024 * 1024)))))

    # Database Configuration
    # Use DATABASE_URL for local/test environments.
    # In production/staging, prefer SUPABASE_DATABASE_URL so deployment config
    # can switch providers without overloading the generic local variable.
    DATABASE_URL = os.getenv('DATABASE_URL', None)
    SUPABASE_DATABASE_URL = os.getenv('SUPABASE_DATABASE_URL', None)
    DB_POOL_SIZE = int(os.getenv('DB_POOL_SIZE', '5'))
    DB_MAX_OVERFLOW = int(os.getenv('DB_MAX_OVERFLOW', '10'))
    DB_POOL_TIMEOUT = int(os.getenv('DB_POOL_TIMEOUT', '30'))
    DB_POOL_RECYCLE_SECONDS = int(os.getenv('DB_POOL_RECYCLE_SECONDS', '3600'))
    
    # CORS
    # Support comma or semicolon or space as delimiters for flexibility
    CORS_ORIGINS = [
        origin.strip() 
        for origin in os.getenv('CORS_ORIGINS', 'http://localhost:5173').replace(';', ',').replace(' ', ',').split(',') 
        if origin.strip()
    ]

    # Additional CSP connect-src entries for separately hosted API/services.
    CSP_CONNECT_SRC = [
        source.strip()
        for source in os.getenv('CSP_CONNECT_SRC', '').replace(';', ',').replace(' ', ',').split(',')
        if source.strip()
    ]
    
    # Optional publish-time static landing snapshot destinations. Use either a
    # local/shared filesystem path or a GCS bucket/blob. The frontend can fetch
    # the resulting object by setting VITE_LANDING_EXAMPLES_STATIC_URL at build
    # time; the API remains the fallback and source of truth.
    LANDING_EXAMPLES_STATIC_PATH = os.getenv('LANDING_EXAMPLES_STATIC_PATH', '')
    LANDING_EXAMPLES_STATIC_GCS_BUCKET = os.getenv('LANDING_EXAMPLES_STATIC_GCS_BUCKET', '')
    LANDING_EXAMPLES_STATIC_GCS_BLOB = os.getenv('LANDING_EXAMPLES_STATIC_GCS_BLOB', 'landing-examples.json')
    # A configured static destination is part of the publish contract and is
    # written before the database revision commits. Bound retries well inside
    # the frontend proxy budget; failure preserves the prior publication.
    LANDING_EXAMPLES_STATIC_UPLOAD_TIMEOUT_SECONDS = max(
        1.0, min(30.0, float(os.getenv('LANDING_EXAMPLES_STATIC_UPLOAD_TIMEOUT_SECONDS', '10')))
    )
    # Reject unexpectedly large public snapshots before either the database
    # cache or static artifact changes. These ceilings protect publish latency,
    # GCS egress, browser parse time, and the landing page's memory footprint.
    LANDING_EXAMPLES_MAX_UNCOMPRESSED_BYTES = max(
        131_072, min(10_000_000, int(os.getenv('LANDING_EXAMPLES_MAX_UNCOMPRESSED_BYTES', '4000000')))
    )
    LANDING_EXAMPLES_MAX_COMPRESSED_BYTES = max(
        65_536, min(5_000_000, int(os.getenv('LANDING_EXAMPLES_MAX_COMPRESSED_BYTES', '500000')))
    )

    # Email
    EMAIL_PROVIDER = os.getenv('EMAIL_PROVIDER', 'test' if ENV in ('testing', 'local') else 'disabled')
    RESEND_EMAIL_API_KEY = os.getenv('RESEND_EMAIL_API_KEY', '')
    RESEND_WEBHOOK_SIGNING_SECRET = os.getenv('RESEND_WEBHOOK_SIGNING_SECRET', '')
    EMAIL_FROM = os.getenv('EMAIL_FROM', 'Fractal Goals <support@fractalgoals.com>')
    APP_BASE_URL = os.getenv('APP_BASE_URL', 'http://localhost:5173' if ENV in ('development', 'testing', 'local') else '')
    PUBLIC_MARKETING_URL = os.getenv('PUBLIC_MARKETING_URL', 'https://fractalgoals.com')

    # Stripe. Unset, nobody can buy a plan (services/billing_service.py). Use a restricted key.
    STRIPE_SECRET_KEY = os.getenv('STRIPE_SECRET_KEY', '')
    STRIPE_WEBHOOK_SECRET = os.getenv('STRIPE_WEBHOOK_SECRET', '')
    STRIPE_PRICE_MONTHLY = os.getenv('STRIPE_PRICE_MONTHLY', '')
    STRIPE_PRICE_ANNUAL = os.getenv('STRIPE_PRICE_ANNUAL', '')

    PASSWORD_RESET_TOKEN_TTL_MINUTES = int(os.getenv('PASSWORD_RESET_TOKEN_TTL_MINUTES', '60'))
    PASSWORD_RESET_EMAIL_COOLDOWN_MINUTES = int(os.getenv('PASSWORD_RESET_EMAIL_COOLDOWN_MINUTES', '5'))
    BETA_INVITE_EMAIL_COOLDOWN_MINUTES = int(os.getenv('BETA_INVITE_EMAIL_COOLDOWN_MINUTES', '10'))

    # Grace window between an erasure request and the irreversible hard delete.
    # This is a published promise in the Privacy Policy and Terms; changing it
    # requires updating both documents and notifying users.
    ACCOUNT_ERASURE_GRACE_DAYS = int(os.getenv('ACCOUNT_ERASURE_GRACE_DAYS', '30'))

    # Canonical legal-document versions. The API, not the browser, decides
    # which versions are acceptable consent evidence.
    TERMS_VERSION = '1.2'
    PRIVACY_VERSION = '1.5'
    PRODUCT_EVENT_RETENTION_DAYS = 180
    WEB_EVENT_RETENTION_DAYS = 90
    PASSWORD_RESET_RECORD_RETENTION_DAYS = 30
    EMAIL_EVENT_RETENTION_DAYS = 730
    ADMIN_AUDIT_RETENTION_DAYS = 730
    BETA_SIGNUP_CLOSED_RETENTION_DAYS = 365
    # Once the nightly export has loaded them, product and web events older than this
    # leave Postgres (admin-adjustable); the retention ceilings above still apply.
    ANALYTICS_LIVE_DAYS = 35
    # The managed database's storage allowance (Supabase free tier: 500 MB).
    DATABASE_STORAGE_QUOTA_MB = int(os.getenv('DATABASE_STORAGE_QUOTA_MB', '500'))

    # Logging
    LOG_LEVEL = os.getenv('LOG_LEVEL', 'INFO')
    LOG_FILE = os.getenv('LOG_FILE', 'server.log')
    
    # Frontend API URL (for documentation/reference)
    # Secret Key for JWT
    # In production, we should fail if these are not set
    JWT_SECRET_KEY = os.getenv('JWT_SECRET_KEY', 'default-jwt-secret-keep-it-safe')
    # HS256 needs at least a 256-bit key; length is a floor, not proof of entropy, so
    # deployments generate the key (e.g. `openssl rand -base64 48`).
    MIN_JWT_SECRET_LENGTH = 32
    KNOWN_PLACEHOLDER_SECRETS = frozenset({
        'default-jwt-secret-keep-it-safe',
        'change-this-to-a-secure-random-string',
        'test-secret-key',
        'browser-ci-secret',
    })
    # Optional least-privilege PostgreSQL role for analytics raw SQL (SET LOCAL ROLE). It needs
    # SELECT on catalog tables only; see docs/architecture/ANALYTICS_SQL_BOUNDARY.md.
    ANALYTICS_SQL_ROLE = os.getenv('ANALYTICS_SQL_ROLE', '').strip() or None
    # How long one request may run before gunicorn kills its worker (Dockerfile, cloudbuild.yaml).
    REQUEST_TIMEOUT_SECONDS = int(os.getenv('GUNICORN_TIMEOUT', '210'))
    JWT_EXPIRATION_HOURS = int(os.getenv('JWT_EXPIRATION_HOURS', '72'))
    JWT_REFRESH_WINDOW_DAYS = int(os.getenv('JWT_REFRESH_WINDOW_DAYS', '7'))
    # Absolute session lifetime from the original login, across all refreshes.
    SESSION_MAX_LIFETIME_DAYS = max(1, int(os.getenv('SESSION_MAX_LIFETIME_DAYS', '30')))
    # Native apps: a short access token, renewed by a rotating refresh token that lapses when unused.
    DEVICE_ACCESS_TOKEN_MINUTES = max(1, int(os.getenv('DEVICE_ACCESS_TOKEN_MINUTES', '60')))
    DEVICE_SESSION_IDLE_DAYS = max(1, int(os.getenv('DEVICE_SESSION_IDLE_DAYS', '60')))
    # Installed apps older than these builds are told to update (blueprints/client_version.py).
    MIN_SUPPORTED_BUILDS = {
        'ios': int(os.getenv('MIN_SUPPORTED_BUILD_IOS', '0')),
        'macos': int(os.getenv('MIN_SUPPORTED_BUILD_MACOS', '0')),
    }
    # Change-log rows older than this are pruned; a device further behind starts from a snapshot.
    SYNC_CHANGE_RETENTION_DAYS = max(1, int(os.getenv('SYNC_CHANGE_RETENTION_DAYS', '30')))
    AUTH_COOKIE_NAME = os.getenv('AUTH_COOKIE_NAME', 'fractal_auth_token')
    CSRF_COOKIE_NAME = os.getenv('CSRF_COOKIE_NAME', 'fractal_csrf_token')
    CSRF_HEADER_NAME = os.getenv('CSRF_HEADER_NAME', 'X-CSRF-Token')
    AUTH_COOKIE_SECURE = os.getenv(
        'AUTH_COOKIE_SECURE',
        'true' if ENV not in ('development', 'testing', 'local') else 'false'
    ).lower() in ('true', '1', 'yes')
    AUTH_COOKIE_SAMESITE = os.getenv(
        'AUTH_COOKIE_SAMESITE',
        'Lax' if ENV in ('development', 'testing', 'local') else 'Strict'
    )

    # The separately deployed MCP adapter is a resource server. The Flask app
    # remains the authorization server and domain execution boundary.
    AGENT_OAUTH_ISSUER = os.getenv('AGENT_OAUTH_ISSUER', '').rstrip('/')
    AGENT_MCP_RESOURCE_URI = os.getenv('AGENT_MCP_RESOURCE_URI', '').rstrip('/')
    AGENT_ADAPTER_ID = os.getenv('AGENT_ADAPTER_ID', 'fractal-agent-mcp')
    AGENT_ADAPTER_SHARED_SECRET = os.getenv('AGENT_ADAPTER_SHARED_SECRET', '')
    AGENT_BRIEF_RETENTION_DAYS = max(30, min(365, int(os.getenv('AGENT_BRIEF_RETENTION_DAYS', '180'))))
    AGENT_ACCESS_TOKEN_TTL_SECONDS = max(300, min(3600, int(os.getenv('AGENT_ACCESS_TOKEN_TTL_SECONDS', '900'))))
    AGENT_REFRESH_TOKEN_TTL_DAYS = max(1, min(365, int(os.getenv('AGENT_REFRESH_TOKEN_TTL_DAYS', '90'))))
    AGENT_RUN_LEASE_SECONDS = max(15, min(300, int(os.getenv('AGENT_RUN_LEASE_SECONDS', '60'))))
    AGENT_EMBEDDED_OPENAI_API_KEY = os.getenv('OPENAI_API_KEY', '')
    AGENT_EMBEDDED_ANTHROPIC_API_KEY = os.getenv('ANTHROPIC_API_KEY', '')
    AGENT_EMBEDDED_OPENAI_MODEL = os.getenv('AGENT_EMBEDDED_OPENAI_MODEL', '').strip()
    AGENT_EMBEDDED_ANTHROPIC_MODEL = os.getenv('AGENT_EMBEDDED_ANTHROPIC_MODEL', '').strip()
    # Explicit, operator-maintained USD per million input/output tokens for the
    # configured model. Zero leaves embedded inference unavailable until priced.
    AGENT_EMBEDDED_OPENAI_INPUT_USD_PER_MILLION = max(0.0, float(os.getenv('AGENT_EMBEDDED_OPENAI_INPUT_USD_PER_MILLION', '0')))
    AGENT_EMBEDDED_OPENAI_OUTPUT_USD_PER_MILLION = max(0.0, float(os.getenv('AGENT_EMBEDDED_OPENAI_OUTPUT_USD_PER_MILLION', '0')))
    AGENT_EMBEDDED_ANTHROPIC_INPUT_USD_PER_MILLION = max(0.0, float(os.getenv('AGENT_EMBEDDED_ANTHROPIC_INPUT_USD_PER_MILLION', '0')))
    AGENT_EMBEDDED_ANTHROPIC_OUTPUT_USD_PER_MILLION = max(0.0, float(os.getenv('AGENT_EMBEDDED_ANTHROPIC_OUTPUT_USD_PER_MILLION', '0')))
    AGENT_EMBEDDED_DAILY_USER_BUDGET_USD = max(0.0, float(os.getenv('AGENT_EMBEDDED_DAILY_USER_BUDGET_USD', '2')))
    AGENT_EMBEDDED_DAILY_DEPLOYMENT_BUDGET_USD = max(0.0, float(os.getenv('AGENT_EMBEDDED_DAILY_DEPLOYMENT_BUDGET_USD', '25')))
    AGENT_EMBEDDED_PRIVACY_APPROVED = os.getenv('AGENT_EMBEDDED_PRIVACY_APPROVED', '').lower() == 'true'
    AGENT_EMBEDDED_MAX_STEPS = max(1, min(8, int(os.getenv('AGENT_EMBEDDED_MAX_STEPS', '6'))))
    # Tool schemas are part of each provider request. Keep enough input budget for
    # the canonical operation contract plus the user's context and bounded output.
    AGENT_EMBEDDED_MAX_TOKENS = max(1024, min(24000, int(os.getenv('AGENT_EMBEDDED_MAX_TOKENS', '16000'))))
    AGENT_EMBEDDED_MAX_SECONDS = max(15, min(180, int(os.getenv('AGENT_EMBEDDED_MAX_SECONDS', '90'))))

    # Rate Limiting Storage URL (Redis-compatible, or memory:// for explicit private-beta mode)
    RATELIMIT_STORAGE_URI = os.getenv('RATELIMIT_STORAGE_URI', 'memory://')
    ALLOW_IN_MEMORY_RATELIMIT = os.getenv('ALLOW_IN_MEMORY_RATELIMIT', 'false').lower() in ('true', '1', 'yes')
    WEB_CONCURRENCY = int(os.getenv('WEB_CONCURRENCY', '1'))

    # Client identity behind the frontend proxy (see request_identity.py). Zero
    # disables forwarded-header trust; production requires the attested chain.
    TRUSTED_PROXY_HOPS = max(0, int(os.getenv('TRUSTED_PROXY_HOPS', '0')))
    TRUSTED_PROXY_SECRET = os.getenv('TRUSTED_PROXY_SECRET', '')
    MIN_TRUSTED_PROXY_SECRET_LENGTH = 32

    # Observability
    SENTRY_TRACES_SAMPLE_RATE = float(os.getenv(
        'SENTRY_TRACES_SAMPLE_RATE',
        '0.1' if ENV not in ('development', 'testing', 'local') else '1.0'
    ))
    SENTRY_PROFILES_SAMPLE_RATE = float(os.getenv(
        'SENTRY_PROFILES_SAMPLE_RATE',
        '0.0' if ENV not in ('development', 'testing', 'local') else '1.0'
    ))

    @classmethod
    def should_auto_run_migrations(cls):
        """Decide whether startup should auto-apply Alembic migrations."""
        raw_value = os.getenv('AUTO_RUN_DB_MIGRATIONS')
        if raw_value is not None:
            return raw_value.lower() in ('true', '1', 'yes', 'on')

        return cls.ENV not in ('production', 'testing')

    @classmethod
    def check_production_security(cls):
        """Verify critical security settings in production/staging environments."""
        if cls.ENV not in ('development', 'testing', 'local'):
            jwt_secret = cls.JWT_SECRET_KEY or ''
            if jwt_secret in cls.KNOWN_PLACEHOLDER_SECRETS:
                raise ValueError(f"CRITICAL: JWT_SECRET_KEY must be set in {cls.ENV} environment!")
            if len(jwt_secret) < cls.MIN_JWT_SECRET_LENGTH or len(set(jwt_secret)) < 8:
                raise ValueError(
                    f"CRITICAL: JWT_SECRET_KEY must be a generated secret of at least "
                    f"{cls.MIN_JWT_SECRET_LENGTH} characters in {cls.ENV}"
                )

            if cls.DEBUG:
                raise ValueError(f"CRITICAL: DEBUG must be false in {cls.ENV} environment!")
            
            if '*' in cls.CORS_ORIGINS:
                raise ValueError(f"CRITICAL: Wildcard CORS origin (*) is NOT allowed in {cls.ENV} environment!")

            if not cls.AUTH_COOKIE_SECURE:
                raise ValueError(f"CRITICAL: AUTH_COOKIE_SECURE must be true in {cls.ENV} environment!")

            if cls.AUTH_COOKIE_SAMESITE not in ('Lax', 'Strict', 'None'):
                raise ValueError("CRITICAL: AUTH_COOKIE_SAMESITE must be Lax, Strict, or None")

            if cls.AUTH_COOKIE_SAMESITE == 'None' and not cls.AUTH_COOKIE_SECURE:
                raise ValueError("CRITICAL: AUTH_COOKIE_SECURE must be true when AUTH_COOKIE_SAMESITE=None")

            if cls.RATELIMIT_STORAGE_URI == 'memory://':
                if not cls.ALLOW_IN_MEMORY_RATELIMIT:
                    raise ValueError(
                        f"CRITICAL: RATELIMIT_STORAGE_URI must use durable shared storage in {cls.ENV} environment, "
                        "or ALLOW_IN_MEMORY_RATELIMIT=true must explicitly opt into private-beta mode."
                    )
                if cls.WEB_CONCURRENCY != 1:
                    raise ValueError(
                        "CRITICAL: Private-beta in-memory rate limiting requires WEB_CONCURRENCY=1 "
                        "so rate-limit counters are not split across worker processes."
                    )

            if cls.EMAIL_PROVIDER == 'resend':
                if not cls.RESEND_EMAIL_API_KEY:
                    raise ValueError(f"CRITICAL: RESEND_EMAIL_API_KEY must be set in {cls.ENV} when EMAIL_PROVIDER=resend")
                if not cls.EMAIL_FROM:
                    raise ValueError(f"CRITICAL: EMAIL_FROM must be set in {cls.ENV} when EMAIL_PROVIDER=resend")
                if not cls.APP_BASE_URL:
                    raise ValueError(f"CRITICAL: APP_BASE_URL must be set in {cls.ENV} when EMAIL_PROVIDER=resend")
                if not cls.RESEND_WEBHOOK_SIGNING_SECRET:
                    raise ValueError(
                        f"CRITICAL: RESEND_WEBHOOK_SIGNING_SECRET must be set in {cls.ENV} when EMAIL_PROVIDER=resend"
                    )
            elif cls.EMAIL_PROVIDER not in ('disabled', 'test'):
                raise ValueError("CRITICAL: EMAIL_PROVIDER must be one of disabled, test, or resend")

            if cls.TRUSTED_PROXY_HOPS < 1:
                raise ValueError(
                    f"CRITICAL: TRUSTED_PROXY_HOPS must be set in {cls.ENV} so rate limits key on the real client"
                )
            if len(cls.TRUSTED_PROXY_SECRET) < cls.MIN_TRUSTED_PROXY_SECRET_LENGTH:
                raise ValueError(
                    f"CRITICAL: TRUSTED_PROXY_SECRET must be at least "
                    f"{cls.MIN_TRUSTED_PROXY_SECRET_LENGTH} characters in {cls.ENV}"
                )

    @classmethod
    def billing_configured(cls):
        return all((
            cls.STRIPE_SECRET_KEY, cls.STRIPE_WEBHOOK_SECRET, cls.STRIPE_PRICE_MONTHLY, cls.STRIPE_PRICE_ANNUAL,
        ))

    @classmethod
    def stripe_price_id(cls, interval):
        return {'month': cls.STRIPE_PRICE_MONTHLY, 'year': cls.STRIPE_PRICE_ANNUAL}[interval]

    @classmethod
    def get_database_url(cls):
        """
        Get the database connection URL.
        
        Strictly requires a PostgreSQL connection URL to be set.
        Only supports PostgreSQL.
        
        Returns:
            str: SQLAlchemy-compatible database URL
        """
        url = cls._select_database_url()
        if not url:
            raise ValueError(
                "CRITICAL: DATABASE_URL must be set, or SUPABASE_DATABASE_URL must be set in production-like environments."
            )

        # Handle Heroku-style postgres:// URLs
        if url.startswith('postgres://'):
            url = url.replace('postgres://', 'postgresql://', 1)
        return cls._normalize_database_url(url)
    
    @classmethod
    def is_postgres(cls):
        """Check if the database is PostgreSQL."""
        return True

    @classmethod
    def get_database_provider(cls):
        """Return the current production database provider label."""
        url = cls.get_database_url()
        hostname = urlparse(url).hostname or ""
        if "supabase" in hostname:
            return "Supabase Postgres"
        return "PostgreSQL"

    @classmethod
    def _select_database_url(cls):
        """Select the appropriate database URL for the current environment."""
        if cls.ENV in ('production', 'staging'):
            return cls.SUPABASE_DATABASE_URL or cls.DATABASE_URL
        return cls.DATABASE_URL

    @classmethod
    def _normalize_database_url(cls, url):
        """Apply provider-specific connection defaults."""
        parsed = urlparse(url)
        hostname = parsed.hostname or ""

        if "supabase" not in hostname:
            return url

        query = dict(parse_qsl(parsed.query, keep_blank_values=True))
        query.setdefault("sslmode", "require")

        normalized = parsed._replace(query=urlencode(query))
        return urlunparse(normalized)
    
    @classmethod
    def get_log_path(cls):
        """Get the absolute path to the log file."""
        if os.path.isabs(cls.LOG_FILE):
            return cls.LOG_FILE
        log_path = BASE_DIR / cls.LOG_FILE
        # Create logs directory if needed
        log_path.parent.mkdir(parents=True, exist_ok=True)
        return str(log_path)
    
    @classmethod
    def print_config(cls):
        """Print current configuration (for debugging)."""
        db_url = cls.get_database_url()
        # Mask password in database URL for security
        if '@' in db_url:
            # Format: postgresql://user:password@host:port/db
            parts = db_url.split('@')
            prefix = parts[0].rsplit(':', 1)[0]  # Remove password
            db_display = f"{prefix}:***@{parts[1]}"
        else:
            db_display = db_url
        
        print("\n" + "="*50)
        print(f"FRACTAL GOALS - {cls.ENV.upper()} ENVIRONMENT")
        print("="*50)
        print(f"Debug Mode:     {cls.DEBUG}")
        print(f"Host:           {cls.HOST}")
        print(f"Port:           {cls.PORT}")
        print(f"Database:       {db_display}")
        print(f"Database Type:  {cls.get_database_provider()}")
        print(f"Log File:       {cls.get_log_path()}")
        print(f"Log Level:      {cls.LOG_LEVEL}")
        print(f"CORS Origins:   {', '.join(cls.CORS_ORIGINS)}")
        print("="*50 + "\n")


# Create a singleton config instance
config = Config()
