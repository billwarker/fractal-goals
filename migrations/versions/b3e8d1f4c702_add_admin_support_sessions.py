"""Admin support sessions, and which support session made a logged change.

Additive: a new table and one nullable column; existing event logs stay null.
"""
from alembic import op
import sqlalchemy as sa

revision = 'b3e8d1f4c702'
down_revision = 'a7c4e2f9b815'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        'admin_support_sessions',
        sa.Column('id', sa.String(), primary_key=True),
        sa.Column('actor_user_id', sa.String(), sa.ForeignKey('users.id', ondelete='SET NULL'), nullable=True),
        sa.Column('target_user_id', sa.String(), sa.ForeignKey('users.id', ondelete='SET NULL'), nullable=True),
        sa.Column('mode', sa.String(length=16), nullable=False),
        sa.Column('root_id', sa.String(), nullable=True),
        sa.Column('started_at', sa.DateTime(), nullable=False),
        sa.Column('expires_at', sa.DateTime(), nullable=False),
        sa.Column('ended_at', sa.DateTime(), nullable=True),
    )
    op.create_index('ix_admin_support_sessions_actor_user_id', 'admin_support_sessions', ['actor_user_id'])
    op.create_index('ix_admin_support_sessions_target_user_id', 'admin_support_sessions', ['target_user_id'])
    op.add_column('event_logs', sa.Column(
        'support_session_id', sa.String(),
        sa.ForeignKey('admin_support_sessions.id', ondelete='SET NULL', name='fk_event_logs_support_session_id'),
        nullable=True,
    ))


def downgrade():
    op.drop_constraint('fk_event_logs_support_session_id', 'event_logs', type_='foreignkey')
    op.drop_column('event_logs', 'support_session_id')
    op.drop_index('ix_admin_support_sessions_target_user_id', table_name='admin_support_sessions')
    op.drop_index('ix_admin_support_sessions_actor_user_id', table_name='admin_support_sessions')
    op.drop_table('admin_support_sessions')
