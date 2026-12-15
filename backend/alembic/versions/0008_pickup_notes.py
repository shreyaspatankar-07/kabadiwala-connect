"""Add optional notes to pickup_requests for the citizen "What items are you selling?" field.

Revision ID: 0008_pickup_notes
Revises: 0007_widen_collector_id_to_64
Create Date: 2026-12-15 02:45:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import context, op

# revision identifiers, used by Alembic.
revision: str = "0008_pickup_notes"
down_revision: str | None = "0007_widen_collector_id_to_64"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    existing_cols = (
        {c["name"] for c in inspector.get_columns("pickup_requests")} if inspector is not None else set()
    )
    if "notes" not in existing_cols:
        op.add_column(
            "pickup_requests",
            sa.Column("notes", sa.Text(), nullable=True),
        )


def downgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)

    existing_cols = (
        {c["name"] for c in inspector.get_columns("pickup_requests")} if inspector is not None else set()
    )
    if "notes" in existing_cols:
        op.drop_column("pickup_requests", "notes")
