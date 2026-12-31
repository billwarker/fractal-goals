"""What each goal deletion took, so it can be undone. Additive: one new, short-lived table."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision = 'c6f1a9d3e8b4'
down_revision = 'b3e8d1f4c702'
branch_labels = None
depends_on = None

JSON = sa.JSON().with_variant(postgresql.JSONB(), 'postgresql')
INDEXED = ('root_id', 'goal_id', 'user_id', 'deleted_at')


def upgrade():
    op.create_table(
        'goal_deletions',
        sa.Column('id', sa.String(), primary_key=True),
        sa.Column('root_id', sa.String(), sa.ForeignKey('goals.id', ondelete='CASCADE'), nullable=False),
        sa.Column('goal_id', sa.String(), sa.ForeignKey('goals.id', ondelete='CASCADE'), nullable=False),
        sa.Column('user_id', sa.String(), sa.ForeignKey('users.id', ondelete='CASCADE'), nullable=False),
        sa.Column('deleted_at', sa.DateTime(), nullable=False),
        sa.Column('goal_ids', JSON, nullable=False),
        sa.Column('note_ids', JSON, nullable=False),
        sa.Column('sequence', JSON, nullable=True),
        sa.Column('restored_at', sa.DateTime(), nullable=True),
    )
    for column in INDEXED:
        op.create_index(f'ix_goal_deletions_{column}', 'goal_deletions', [column])


def downgrade():
    for column in reversed(INDEXED):
        op.drop_index(f'ix_goal_deletions_{column}', table_name='goal_deletions')
    op.drop_table('goal_deletions')
