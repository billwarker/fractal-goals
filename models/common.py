import sqlalchemy as sa
from sqlalchemy import Boolean, Column, Date, String, DateTime, Integer, ForeignKey, Text
from sqlalchemy.orm import relationship
import uuid
from sqlalchemy.dialects.postgresql import JSONB
from .base import Base, utc_now, JSON_TYPE

class Note(Base):
    __tablename__ = 'notes'
    
    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    root_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False, index=True)
    
    # Validated semantic target, including circuit_run and circuit_round.
    context_type = Column(String, nullable=False)
    context_id = Column(String, nullable=False, index=True)
    
    __table_args__ = (
        sa.Index('ix_notes_root_context_deleted', 'root_id', 'context_type', 'context_id', 'deleted_at'),
        # Notes feed, day filter and heatmap read live notes of one fractal by time.
        sa.Index('ix_notes_root_live_created', 'root_id', 'created_at', postgresql_where=sa.text('deleted_at IS NULL')),
        sa.CheckConstraint(
            "note_kind IS NULL OR note_kind IN ('goal_completion', 'goal_review')", name='ck_notes_note_kind',
        ),
        sa.CheckConstraint(
            "context_type IN ('root', 'goal', 'session', 'program', 'program_date', 'activity_instance',"
            " 'activity_definition', 'circuit_run', 'circuit_round')",
            name='ck_notes_context_type',
        ),
        # A program-date note belongs to one calendar date of a program.
        sa.CheckConstraint(
            "context_type <> 'program_date' OR (program_id IS NOT NULL AND calendar_date IS NOT NULL)",
            name='ck_notes_program_date_shape',
        ),
        # Only a next-time pin can be consumed (services/note_carry_forward.py).
        sa.CheckConstraint(
            'carry_forward_at IS NOT NULL OR (carried_into_instance_id IS NULL AND carried_into_session_id IS NULL)',
            name='ck_notes_carry_forward_shape',
        ),
        sa.CheckConstraint("review_data IS NULL OR note_kind = 'goal_review'", name='ck_notes_review_data'),
        sa.Index(
            'ix_notes_program_calendar_date', 'program_id', 'calendar_date',
            postgresql_where=sa.text('deleted_at IS NULL AND calendar_date IS NOT NULL'),
        ),
        sa.Index(
            'ix_notes_pending_carry', 'root_id', 'activity_definition_id',
            postgresql_where=sa.text(
                'carry_forward_at IS NOT NULL AND carried_into_instance_id IS NULL AND deleted_at IS NULL'
                ' AND carried_into_session_id IS NULL'
            ),
        ),
    )
    
    session_id = Column(String, ForeignKey('sessions.id', ondelete='CASCADE'), nullable=True, index=True)
    activity_instance_id = Column(String, ForeignKey('activity_instances.id', ondelete='SET NULL'), nullable=True, index=True)
    activity_definition_id = Column(String, ForeignKey('activity_definitions.id', ondelete='SET NULL'), nullable=True, index=True)
    goal_id = Column(String, ForeignKey('goals.id', ondelete='SET NULL'), nullable=True, index=True)

    activity_set_id = Column(String, ForeignKey('activity_sets.id', ondelete='SET NULL'), nullable=True, index=True)

    content = Column(Text, nullable=False)
    note_kind = Column(String, nullable=True, index=True)
    agent_grant_id = Column(String, ForeignKey('agent_grants.id', ondelete='SET NULL'), nullable=True, index=True)
    agent_run_id = Column(String, ForeignKey('agent_runs.id', ondelete='SET NULL'), nullable=True, index=True)
    pinned_at = Column(DateTime, nullable=True)
    # Program-date notes: one calendar date of a program. `program_id` is also set on program notes.
    program_id = Column(String, ForeignKey('programs.id', ondelete='CASCADE'), nullable=True, index=True)
    calendar_date = Column(Date, nullable=True)
    # "Pin to next": set while pending, kept once consumed: an activity note by the next instance of its
    # activity (`carried_into_instance_id`), a session note by the next session (`carried_into_session_id`).
    carry_forward_at = Column(DateTime, nullable=True)
    carried_into_instance_id = Column(
        String, ForeignKey('activity_instances.id', ondelete='SET NULL'), nullable=True, index=True,
    )
    carried_into_session_id = Column(String, ForeignKey('sessions.id', ondelete='SET NULL'), nullable=True, index=True)
    # Structured goal review answers; `content` is derived from them (services/goal_review_content.py).
    # none_as_null: a note without answers stores SQL NULL, not JSON null (ck_notes_review_data).
    review_data = Column(JSONB(none_as_null=True), nullable=True)

    created_at = Column(DateTime, default=utc_now)
    updated_at = Column(DateTime, default=utc_now, onupdate=utc_now)
    deleted_at = Column(DateTime, nullable=True)

    session = relationship("Session", backref="notes_list", foreign_keys=[session_id])
    activity_instance = relationship("ActivityInstance", backref="notes_list", foreign_keys=[activity_instance_id])
    activity_set = relationship("ActivitySet")
    activity_definition = relationship("ActivityDefinition", backref="notes_list")
    goal = relationship("Goal", foreign_keys=[goal_id])
    program = relationship("Program")
    attachments = relationship("NoteAttachment", order_by="NoteAttachment.position", lazy="selectin", passive_deletes=True)

class NoteFilter(Base):
    """A named, clickable Notes page filter; its spec is validated by services/note_filter_spec.py."""
    __tablename__ = 'note_filters'
    __table_args__ = (
        sa.UniqueConstraint('root_id', 'name', name='uq_note_filters_root_name'),
    )

    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    root_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False, index=True)
    name = Column(String(60), nullable=False)
    spec = Column(JSON_TYPE, nullable=False)
    position = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime, default=utc_now, nullable=False)
    updated_at = Column(DateTime, default=utc_now, onupdate=utc_now, nullable=False)


class AnalyticsDashboard(Base):
    __tablename__ = 'analytics_dashboards'

    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    root_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False, index=True)
    user_id = Column(String, ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    name = Column(String, nullable=False)
    kind = Column(String, nullable=False, server_default='dashboard', default='dashboard')
    layout = Column(JSON_TYPE, nullable=False)
    # Pinned saved analytics list first; last_opened_at orders the rest (opening doesn't touch updated_at).
    pinned = Column(Boolean, nullable=False, default=False, server_default=sa.text('false'))
    last_opened_at = Column(DateTime, nullable=True)
    open_count = Column(Integer, nullable=False, default=0, server_default=sa.text('0'))

    __table_args__ = (
        sa.Index('ix_analytics_dashboards_root_user_deleted', 'root_id', 'user_id', 'deleted_at'),
    )

    created_at = Column(DateTime, default=utc_now)
    updated_at = Column(DateTime, default=utc_now, onupdate=utc_now)
    deleted_at = Column(DateTime, nullable=True)


class GoalAnalyticsView(Base):
    """A saved analytics view shown on a goal (in order). Links point at the view, so edits to the
    view show on every goal; deleting the view removes its links."""
    __tablename__ = 'goal_analytics_views'

    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    root_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False, index=True)
    goal_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False)
    dashboard_id = Column(String, ForeignKey('analytics_dashboards.id', ondelete='CASCADE'), nullable=False, index=True)
    position = Column(Integer, nullable=False, default=0, server_default=sa.text('0'))
    created_at = Column(DateTime, default=utc_now)

    __table_args__ = (
        sa.UniqueConstraint('goal_id', 'dashboard_id', name='uq_goal_analytics_views_goal_dashboard'),
        sa.Index('ix_goal_analytics_views_goal_position', 'goal_id', 'position'),
    )


class PageSurfaceLayout(Base):
    """User-configurable page surface (canvas) layout.

    A surface places a goal-tree region and optional widgets on the shared
    grid-cell engine. The ``page`` discriminator keeps the table extensible to
    other pages beyond goals; ``desktop_config``/``mobile_config`` store the two
    responsive variants of the surface payload (grid layout + panel contents).
    """

    __tablename__ = 'page_surface_layouts'

    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    root_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False, index=True)
    user_id = Column(String, ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    page = Column(String, nullable=False)
    name = Column(String, nullable=False)
    is_default = Column(Boolean, nullable=False, server_default=sa.text('false'), default=False)
    desktop_config = Column(JSON_TYPE, nullable=False)
    mobile_config = Column(JSON_TYPE, nullable=False)

    __table_args__ = (
        sa.Index(
            'ix_page_surface_layouts_root_user_page_deleted',
            'root_id', 'user_id', 'page', 'deleted_at',
        ),
    )

    created_at = Column(DateTime, default=utc_now)
    updated_at = Column(DateTime, default=utc_now, onupdate=utc_now)
    deleted_at = Column(DateTime, nullable=True)


class AnalyticsQueryProfile(Base):
    __tablename__ = 'analytics_query_profiles'

    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(String, ForeignKey('users.id', ondelete='CASCADE'), nullable=False, index=True)
    name = Column(String, nullable=False)
    description = Column(Text, nullable=True)
    query_spec = Column(JSON_TYPE, nullable=False)
    visualization_spec = Column(JSON_TYPE, nullable=True)
    spec_version = Column(Integer, nullable=False, default=1, server_default='1')
    created_at = Column(DateTime, default=utc_now)
    updated_at = Column(DateTime, default=utc_now, onupdate=utc_now)
    deleted_at = Column(DateTime, nullable=True)

    __table_args__ = (
        sa.Index('ix_analytics_query_profiles_user_deleted', 'user_id', 'deleted_at'),
        sa.Index(
            'uq_analytics_query_profiles_active_user_name',
            'user_id',
            'name',
            unique=True,
            postgresql_where=deleted_at.is_(None),
        ),
    )

class EventLog(Base):
    __tablename__ = 'event_logs'
    __table_args__ = (
        sa.Index('ix_event_logs_root_timestamp_desc', 'root_id', sa.text('timestamp DESC')),
        sa.Index('ix_event_logs_root_event_type_timestamp_desc', 'root_id', 'event_type', sa.text('timestamp DESC')),
        sa.Index(
            'ix_event_logs_root_association_goal_timestamp_desc',
            'root_id',
            sa.text("(payload ->> 'goal_id')"),
            sa.text('timestamp DESC'),
            postgresql_where=sa.text(
                "event_type IN ('activity.associated', 'activity.disassociated', "
                "'activity_group.associated', 'activity_group.disassociated')"
            ),
        ),
        # Global time-window aggregation (admin usage) and BigQuery export
        # keyset pagination.
        sa.Index('ix_event_logs_timestamp_id', 'timestamp', 'id'),
        sa.UniqueConstraint('event_id', name='uq_event_logs_event_id'),
    )
    
    id = Column(String, primary_key=True, default=lambda: str(uuid.uuid4()))
    root_id = Column(String, ForeignKey('goals.id', ondelete='CASCADE'), nullable=False, index=True)
    
    event_type = Column(String, nullable=False)
    entity_type = Column(String, nullable=True)
    entity_id = Column(String, nullable=True)
    
    description = Column(Text, nullable=True)
    payload = Column(JSON_TYPE, nullable=True)
    
    source = Column(String, nullable=True)
    event_id = Column(String(80), nullable=True)
    # Set when an administrator made the change in a support session; owners see only that it was support.
    support_session_id = Column(String, ForeignKey('admin_support_sessions.id', ondelete='SET NULL'), nullable=True)
    timestamp = Column(DateTime, default=utc_now)


class AppSetting(Base):
    __tablename__ = 'app_settings'

    key = Column(String, primary_key=True)
    value = Column(JSON_TYPE, nullable=False)
    created_at = Column(DateTime, default=utc_now)
    updated_at = Column(DateTime, default=utc_now, onupdate=utc_now)
