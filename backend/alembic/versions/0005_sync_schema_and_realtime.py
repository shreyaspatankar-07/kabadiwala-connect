"""Reconcile ORM schema drift, add pickup_requests metadata, and enable Supabase Realtime.

Revision ID: 0005_sync_schema_and_realtime
Revises: 0004_system_configs
Create Date: 2026-12-11 00:45:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "0005_sync_schema_and_realtime"
down_revision: str | None = "0004_system_configs"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    bind = op.get_bind()
    is_pg = bind.dialect.name == "postgresql"

    # 1. Add 'public' to userrole enum on PostgreSQL
    if is_pg:
        with op.get_context().autocommit_block():
            op.execute("ALTER TYPE userrole ADD VALUE IF NOT EXISTS 'public';")

    # 2. Reconcile users columns (name, address)
    op.add_column("users", sa.Column("name", sa.String(length=255), nullable=True))
    op.add_column("users", sa.Column("address", sa.Text(), nullable=True))

    # 3. Reconcile double-confirmation flags on transactions and ledger_entries
    op.add_column(
        "transactions",
        sa.Column(
            "collector_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    op.add_column(
        "transactions",
        sa.Column(
            "recycler_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    op.create_index(
        op.f("ix_transactions_collector_confirmed"),
        "transactions",
        ["collector_confirmed"],
        unique=False,
    )
    op.create_index(
        op.f("ix_transactions_recycler_confirmed"),
        "transactions",
        ["recycler_confirmed"],
        unique=False,
    )

    op.add_column(
        "ledger_entries",
        sa.Column(
            "collector_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    op.add_column(
        "ledger_entries",
        sa.Column(
            "recycler_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    op.create_index(
        op.f("ix_ledger_entries_collector_confirmed"),
        "ledger_entries",
        ["collector_confirmed"],
        unique=False,
    )
    op.create_index(
        op.f("ix_ledger_entries_recycler_confirmed"),
        "ledger_entries",
        ["recycler_confirmed"],
        unique=False,
    )

    # 4. Add weight_category and preferred_time_slot to pickup_requests
    op.add_column(
        "pickup_requests",
        sa.Column("weight_category", sa.String(length=32), nullable=True),
    )
    op.add_column(
        "pickup_requests",
        sa.Column("preferred_time_slot", sa.String(length=64), nullable=True),
    )

    # 5. Enable Supabase Realtime replication safely on core sync tables
    if is_pg:
        op.execute(
            """
            DO $$
            BEGIN
                IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
                    BEGIN
                        ALTER PUBLICATION supabase_realtime ADD TABLE prices, pickup_requests, transactions, traceability;
                    EXCEPTION WHEN duplicate_object THEN
                        NULL;
                    END;
                END IF;
            END
            $$;
            """
        )


def downgrade() -> None:
    bind = op.get_bind()
    if bind.dialect.name == "postgresql":
        op.execute(
            """
            DO $$
            BEGIN
                IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
                    BEGIN
                        ALTER PUBLICATION supabase_realtime DROP TABLE prices, pickup_requests, transactions, traceability;
                    EXCEPTION WHEN undefined_object OR undefined_table THEN
                        NULL;
                    END;
                END IF;
            END
            $$;
            """
        )

    op.drop_column("pickup_requests", "preferred_time_slot")
    op.drop_column("pickup_requests", "weight_category")

    op.drop_index(op.f("ix_ledger_entries_recycler_confirmed"), table_name="ledger_entries")
    op.drop_index(op.f("ix_ledger_entries_collector_confirmed"), table_name="ledger_entries")
    op.drop_column("ledger_entries", "recycler_confirmed")
    op.drop_column("ledger_entries", "collector_confirmed")

    op.drop_index(op.f("ix_transactions_recycler_confirmed"), table_name="transactions")
    op.drop_index(op.f("ix_transactions_collector_confirmed"), table_name="transactions")
    op.drop_column("transactions", "recycler_confirmed")
    op.drop_column("transactions", "collector_confirmed")

    op.drop_column("users", "address")
    op.drop_column("users", "name")
