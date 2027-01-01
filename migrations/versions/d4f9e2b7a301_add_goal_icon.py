"""Add optional per-goal icon override column to goals. Additive: one nullable column."""
from alembic import op
import sqlalchemy as sa

revision = 'd4f9e2b7a301'
down_revision = 'a7d4e2b9c1f6'
branch_labels = None
depends_on = None

GOAL_ICON_CHECK = (
    "icon IS NULL OR icon IN ("
    "'circle', 'square', 'triangle', 'star', 'hexagon', 'diamond', 'twelve-point-star', "
    "'impossible-ring', 'cube-star', 'penrose-tribar', 'impossible-cube'"
    ")"
)


def upgrade():
    op.add_column('goals', sa.Column('icon', sa.String(), nullable=True))
    op.create_check_constraint('ck_goals_icon', 'goals', GOAL_ICON_CHECK)


def downgrade():
    op.drop_constraint('ck_goals_icon', 'goals', type_='check')
    op.drop_column('goals', 'icon')
