"""What a Stripe subscription looks like now, for the plan card. Additive: three nullable columns, one unique index.

No code wrote stripe_customer_id before this revision, so the unique index has no rows to conflict with.
"""
from alembic import op
import sqlalchemy as sa

revision = 'a7d4e2b9c1f6'
down_revision = 'c6f1a9d3e8b4'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('users', sa.Column('subscription_interval', sa.String(16), nullable=True))
    op.add_column('users', sa.Column('subscription_period_end', sa.DateTime(), nullable=True))
    op.add_column('users', sa.Column('subscription_ends_at', sa.DateTime(), nullable=True))
    op.create_index('ix_users_stripe_customer_id', 'users', ['stripe_customer_id'], unique=True)


def downgrade():
    op.drop_index('ix_users_stripe_customer_id', table_name='users')
    op.drop_column('users', 'subscription_ends_at')
    op.drop_column('users', 'subscription_period_end')
    op.drop_column('users', 'subscription_interval')
