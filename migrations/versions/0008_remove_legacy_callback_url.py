"""Remove the superseded direct callback destination.

Revision ID: 0008_remove_legacy_callback_url
Revises: 0007_worker_removal
Create Date: 2026-08-07
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0008_remove_legacy_callback_url"
down_revision: str | None = "0007_worker_removal"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.drop_column("job_requests", "callback_url")


def downgrade() -> None:
    op.add_column("job_requests", sa.Column("callback_url", sa.Text(), nullable=True))
