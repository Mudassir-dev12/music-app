"""0006_music_preferences

Revision ID: 0006_music_preferences
Revises: 0005_remove_identities
Create Date: 2026-11-30 19:50:00.000000

"""
from alembic import op
import sqlalchemy as sa

revision = "0006_music_preferences"
down_revision = "0005_remove_identities"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "user_music_preferences",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("preferred_genres", sa.Text(), nullable=False),
        sa.Column("favourite_artists", sa.Text(), nullable=False),
        sa.Column("preferred_languages", sa.Text(), nullable=False),
        sa.Column("preferred_moods", sa.Text(), nullable=False),
        sa.Column(
            "onboarding_completed",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id"),
    )
    op.create_index(
        "ix_user_music_preferences_user_id",
        "user_music_preferences",
        ["user_id"],
        unique=True,
    )

    op.create_table(
        "user_recommendation_history",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("song_video_id", sa.String(length=32), nullable=False),
        sa.Column("recommendation_source", sa.String(length=64), nullable=False),
        sa.Column("interaction_type", sa.String(length=32), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_user_recommendation_history_user_id",
        "user_recommendation_history",
        ["user_id"],
        unique=False,
    )
    op.create_index(
        "ix_user_recommendation_history_song_video_id",
        "user_recommendation_history",
        ["song_video_id"],
        unique=False,
    )
    op.create_index(
        "ix_user_rec_history_user_created",
        "user_recommendation_history",
        ["user_id", "created_at"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index(
        "ix_user_rec_history_user_created",
        table_name="user_recommendation_history",
    )
    op.drop_index(
        "ix_user_recommendation_history_song_video_id",
        table_name="user_recommendation_history",
    )
    op.drop_index(
        "ix_user_recommendation_history_user_id",
        table_name="user_recommendation_history",
    )
    op.drop_table("user_recommendation_history")

    op.drop_index(
        "ix_user_music_preferences_user_id",
        table_name="user_music_preferences",
    )
    op.drop_table("user_music_preferences")
