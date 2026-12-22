from .base import (
    Base, JSON_TYPE, utc_now, format_utc, _safe_load_json,
    get_engine, reset_engine, init_db, get_scoped_session, remove_session, get_session
)
from .user import User, SignupInviteKey, BetaSignupRequest, PasswordResetToken, EmailDeliveryEvent, EmailWebhookEvent, AdminAuditEvent, AdminSupportSession
from .goal import (
    GoalLevel, Goal, GoalPauseInterval, GoalDeletion, GoalSequenceTrack, GoalCompletionCondition, GoalConditionMetricRule, GoalConditionTag,
    COMPLETION_CONDITION_ACTIVITY_THRESHOLD, COMPLETION_CONDITION_CHILDREN, COMPLETION_CONDITION_MANUAL,
    COMPLETION_CONDITIONS, COMPLETION_SOURCES, CONDITION_NAME_MAX_LENGTH, PAUSE_REASON_MANUAL, PAUSE_REASON_SEQUENCE,
    session_goals, activity_goal_associations, activity_instance_goal_associations, goal_activity_group_associations,
    session_template_goals, program_day_goals,
    get_all_root_goals, get_goal_by_id, get_root_id_for_goal, 
    validate_root_goal, delete_goal_recursive
)
from .activity import (
    ActivityGroup, ActivityDefinition, MetricDefinition, FractalMetricDefinition,
    SplitDefinition, ActivityInstance, ActivitySet, MetricValue,
    ActivityTagFamily, ActivityTagDefinition, ActivityInstanceTag, ActivitySetTag, ActivityInstanceCompareTag,
    ActivityProgressChart, ActivityProgressDefault, ActivityProgressDefaultTag,
    TAG_ORDER,
)
from .circuit import (
    CircuitDefinition, CircuitSlot, CircuitRun, CircuitRunSlot,
    CircuitRound, CircuitRoundMember, CircuitScopeTag, SessionWorkInterval,
)
from .session import (
    Session, SessionTemplate, SessionTemplateStats, TemplateSectionStats, ActivityDurationStats,
    get_session_by_id, get_all_sessions,
    get_sessions_for_root, get_immediate_goals_for_session, delete_session
)
from .program import (
    Program, ProgramBlock, ProgramDay, ProgramDayTemplate, ProgramDaySession,
    ProgramDayActivityCondition, ProgramDayActivityConditionTag,
    ProgramDayStatusOverride, ProgramDaySessionCredit, ProgramDayOccurrenceSchedule, ProgramDayOccurrenceExclusion, ProgramSessionPlan,
    program_day_templates, program_goals, program_block_goals
)
from .calendar_period import CalendarPeriod, CALENDAR_PERIOD_KINDS
from .common import AnalyticsDashboard, AnalyticsQueryProfile, AppSetting, GoalAnalyticsView, Note, NoteFilter, EventLog, PageSurfaceLayout
from .product_event import AnalyticsErasure, ProductEvent, WebEvent
from .idempotency import IdempotencyRecord
from .device import DEVICE_PLATFORMS, DeviceRefreshToken, UserDevice
from .sync import SyncChange, SyncConflict, SyncFieldEdit
from .storage import StorageConnection, StorageAuthorization, MediaAsset, NoteAttachment, GoalAttachment, StorageUpload
from .agent import (
    AgentOAuthClient, AgentGrant, AgentAuthorizationCode, AgentCredential,
    AgentTaskBrief, AgentProposal, AgentApproval, AgentRun, AgentOperation,
    AgentChangeCursor, AgentOutboxEvent,
    AgentEmbeddedConversation, AgentEmbeddedMessage, AgentEmbeddedRun,
    AgentEmbeddedDailyBudget, AgentEmbeddedUsage,
)

# Legacy ALIASES for backward compatibility (Optional)
PracticeSession = Session
