"""What deleting a goal would take, and undoing a deletion (services/_goal_deletion.py)."""
from blueprints.api_utils import service_call
from blueprints.auth_api import token_required
from services.goal_service import GoalService


def register_goal_deletion_routes(blueprint):
    @blueprint.route('/<root_id>/goals/<goal_id>/delete-preview', methods=['GET'])
    @token_required
    def get_goal_delete_preview(current_user, root_id, goal_id):
        """The goals under it, notes, links, and the sequence step its deletion would begin."""
        return service_call(
            lambda db: GoalService(db).get_delete_preview(root_id, goal_id, current_user.id),
            "Error reading what deleting the goal takes",
        )

    @blueprint.route('/<root_id>/goal-deletions/<deletion_id>/restore', methods=['POST'])
    @token_required
    def restore_goal_deletion(current_user, root_id, deletion_id):
        """Undo a goal deletion within a day of it. Undoing it again answers the same."""
        return service_call(
            lambda db: GoalService(db).restore_deletion(root_id, deletion_id, current_user.id),
            "Error restoring the goal",
        )
