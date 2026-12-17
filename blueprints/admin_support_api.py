"""Admin routes that start, read and end support sessions (blueprints/support_access.py)."""
from blueprints.auth_api import token_required
from services.admin_support_service import AdminSupportService
from validators import AdminSupportSessionCreateSchema, validate_request


def register_support_session_routes(blueprint, admin_action):
    """`admin_action(current_user, action, failure_message, service_class)` is admin_api's database boundary."""

    @blueprint.route('/support-sessions', methods=['POST'])
    @token_required
    @validate_request(AdminSupportSessionCreateSchema)
    def start_support_session(current_user, validated_data):
        return admin_action(
            current_user,
            lambda service: service.start(
                current_user, validated_data['user_id'], validated_data['mode'], validated_data.get('root_id'),
            ),
            "Error starting support session",
            AdminSupportService,
        )

    @blueprint.route('/support-sessions/<session_id>', methods=['GET'])
    @token_required
    def get_support_session(current_user, session_id):
        return admin_action(
            current_user, lambda service: service.get(current_user, session_id),
            "Error reading support session", AdminSupportService,
        )

    @blueprint.route('/support-sessions/<session_id>/end', methods=['POST'])
    @token_required
    def end_support_session(current_user, session_id):
        return admin_action(
            current_user, lambda service: service.end(current_user, session_id),
            "Error ending support session", AdminSupportService,
        )
