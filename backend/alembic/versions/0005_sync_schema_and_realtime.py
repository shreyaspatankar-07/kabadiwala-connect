"""Reconcile ORM schema drift, add pickup_requests metadata, and enable Supabase Realtime.

Revision ID: 0005_sync_schema_and_realtime
Revises: 0004_system_configs
Create Date: 2026-12-11 00:45:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import context, op

# revision identifiers, used by Alembic.
revision: str = "0005_sync_schema_and_realtime"
down_revision: str | None = "0004_system_configs"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _add_column_if_missing(
    inspector: sa.Inspector | None, table: str, column: sa.Column
) -> None:
    if inspector is not None:
        existing_cols = {c["name"] for c in inspector.get_columns(table)}
        if column.name in existing_cols:
            return
    op.add_column(table, column)


def _create_index_if_missing(
    inspector: sa.Inspector | None, index_name: str, table: str, columns: list[str]
) -> None:
    if inspector is not None:
        existing_indexes = {idx["name"] for idx in inspector.get_indexes(table)}
        if index_name in existing_indexes:
            return
    op.create_index(index_name, table, columns, unique=False, if_not_exists=True)


def upgrade() -> None:
    bind = op.get_bind()
    inspector = None if context.is_offline_mode() else sa.inspect(bind)
    is_pg = bind.dialect.name == "postgresql"

    # 1. Add 'public' to userrole enum on PostgreSQL safely using autocommit_block when missing
    if is_pg:
        has_public = False
        if not context.is_offline_mode():
            has_public = (
                bind.execute(
                    sa.text(
                        "SELECT 1 FROM pg_enum e "
                        "JOIN pg_type t ON e.enumtypid = t.oid "
                        "WHERE t.typname = 'userrole' AND e.enumlabel = 'public'"
                    )
                ).first()
                is not None
            )
        if not has_public:
            with op.get_context().autocommit_block():
                op.execute("ALTER TYPE userrole ADD VALUE IF NOT EXISTS 'public';")

    # 2. Reconcile users columns (name, address)
    _add_column_if_missing(inspector, "users", sa.Column("name", sa.String(length=255), nullable=True))
    _add_column_if_missing(inspector, "users", sa.Column("address", sa.Text(), nullable=True))

    # 3. Reconcile double-confirmation flags on transactions and ledger_entries
    _add_column_if_missing(
        inspector,
        "transactions",
        sa.Column(
            "collector_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    _add_column_if_missing(
        inspector,
        "transactions",
        sa.Column(
            "recycler_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    _create_index_if_missing(
        inspector, op.f("ix_transactions_collector_confirmed"), "transactions", ["collector_confirmed"]
    )
    _create_index_if_missing(
        inspector, op.f("ix_transactions_recycler_confirmed"), "transactions", ["recycler_confirmed"]
    )

    _add_column_if_missing(
        inspector,
        "ledger_entries",
        sa.Column(
            "collector_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    _add_column_if_missing(
        inspector,
        "ledger_entries",
        sa.Column(
            "recycler_confirmed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    _create_index_if_missing(
        inspector,
        op.f("ix_ledger_entries_collector_confirmed"),
        "ledger_entries",
        ["collector_confirmed"],
    )
    _create_index_if_missing(
        inspector,
        op.f("ix_ledger_entries_recycler_confirmed"),
        "ledger_entries",
        ["recycler_confirmed"],
    )

    # 4. Add weight_category and preferred_time_slot to pickup_requests
    _add_column_if_missing(
        inspector,
        "pickup_requests",
        sa.Column("weight_category", sa.String(length=32), nullable=True),
    )
    _add_column_if_missing(
        inspector,
        "pickup_requests",
        sa.Column("preferred_time_slot", sa.String(length=64), nullable=True),
    )

    # 5. Enable Supabase Realtime replication safely on core sync tables
    if is_pg:
        op.execute(
            """
            DO $$
            DECLARE
                t text;
            BEGIN
                IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
                    FOREACH t IN ARRAY ARRAY[
                        'pickup_requests',
                        'handover_batches',
                        'prices',
                        'collector_profiles',
                        'transactions',
                        'traceability'
                    ] LOOP
                        IF EXISTS (
                            SELECT 1 FROM pg_tables
                            WHERE schemaname = 'public' AND tablename = t
                        ) AND NOT EXISTS (
                            SELECT 1 FROM pg_publication_tables
                            WHERE pubname = 'supabase_realtime'
                              AND schemaname = 'public'
                              AND tablename = t
                        ) THEN
                            EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
                        END IF;
                    END LOOP;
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
