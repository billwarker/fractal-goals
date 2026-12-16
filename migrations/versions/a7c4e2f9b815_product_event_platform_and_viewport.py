"""Which app and screen size a signed-in event came from.

Additive: two nullable columns; rows recorded before stay null.
"""
from alembic import op
import sqlalchemy as sa

revision = 'a7c4e2f9b815'
down_revision = 'f6a1c3e8d402'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('product_events', sa.Column('platform', sa.String(length=16), nullable=True))
    op.add_column('product_events', sa.Column('viewport', sa.String(length=8), nullable=True))


def downgrade():
    op.drop_column('product_events', 'viewport')
    op.drop_column('product_events', 'platform')
