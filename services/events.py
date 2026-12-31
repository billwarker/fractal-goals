"""
Event System for Fractal Goals

A generalized pub/sub event system that enables loose coupling between
components. Any part of the application can emit events, and any number
of handlers can subscribe to react to those events.

Usage:
    from services.events import event_bus, Event
    
    # Register a handler
    @event_bus.on('goal.completed')
    def handle_goal_completed(event):
        logger.info("Goal %s was completed", event.data['goal_id'])
    
    # Emit an event
    event_bus.emit(Event('goal.completed', {'goal_id': '123', 'goal_name': 'My Goal'}))

Event Naming Convention:
    Use dot-notation: <entity>.<action>
    Examples:
        - session.completed
        - goal.completed  
        - goal.uncompleted
        - activity.created
        - program.updated
"""

import logging
from datetime import datetime, timezone
from typing import Any, Callable, Dict, List, Optional
from dataclasses import dataclass, field
from concurrent.futures import ThreadPoolExecutor
import uuid

logger = logging.getLogger(__name__)


def current_support_session_id() -> Optional[str]:
    """The admin support session making this request's changes, if any (blueprints/support_access.py)."""
    from flask import g, has_request_context
    return getattr(g, 'support_session_id', None) if has_request_context() else None


@dataclass
class Event:
    """
    Represents a domain event.
    
    Attributes:
        name: Event name in dot-notation (e.g., 'goal.completed')
        data: Event payload containing relevant data
        id: Unique event ID for tracking/debugging
        timestamp: When the event was created
        source: Optional identifier of what triggered this event
        support_session_id: The admin support session that made the change, captured from the request
    """
    name: str
    data: Dict[str, Any] = field(default_factory=dict)
    id: str = field(default_factory=lambda: str(uuid.uuid4()))
    timestamp: datetime = field(default_factory=lambda: datetime.now(timezone.utc))
    source: Optional[str] = None
    context: Dict[str, Any] = field(default_factory=dict, repr=False)
    support_session_id: Optional[str] = field(default_factory=current_support_session_id, repr=False)
    
    def __repr__(self):
        return f"Event({self.name}, data={self.data}, id={self.id[:8]})"


@dataclass
class EventHandlerFailure:
    event: Event
    handler_name: str
    error: Exception

    @property
    def root_id(self) -> Optional[str]:
        return self.event.data.get("root_id")


class EventBus:
    """
    Central event dispatcher that manages event subscriptions and emissions.
    
    Supports:
    - Exact event name matching (e.g., 'goal.completed')
    - Wildcard matching (e.g., 'goal.*' matches all goal events)
    - Global handlers (e.g., '*' matches all events)
    """
    
    def __init__(self):
        self._handlers: Dict[str, List[Callable[[Event], None]]] = {}
        self._failure_handlers: List[Callable[[EventHandlerFailure], None]] = []
        self._enabled = True
        self._executor = ThreadPoolExecutor(max_workers=4, thread_name_prefix="event-bus")
    
    def on(self, event_name: str):
        """
        Decorator to register an event handler.
        
        Usage:
            @event_bus.on('goal.completed')
            def my_handler(event):
                pass
        """
        def decorator(handler: Callable[[Event], None]):
            self.subscribe(event_name, handler)
            return handler
        return decorator
    
    def subscribe(self, event_name: str, handler: Callable[[Event], None]):
        """Register a handler for an event type."""
        if event_name not in self._handlers:
            self._handlers[event_name] = []
        self._handlers[event_name].append(handler)
        logger.debug(f"Subscribed {handler.__name__} to '{event_name}'")
    
    def unsubscribe(self, event_name: str, handler: Callable[[Event], None]):
        """Remove a handler from an event type."""
        if event_name in self._handlers:
            self._handlers[event_name] = [h for h in self._handlers[event_name] if h != handler]

    def subscribe_failures(self, handler: Callable[[EventHandlerFailure], None]):
        """Register a callback that is invoked when an event handler fails."""
        self._failure_handlers.append(handler)

    def unsubscribe_failures(self, handler: Callable[[EventHandlerFailure], None]):
        """Remove a failure callback."""
        self._failure_handlers = [h for h in self._failure_handlers if h != handler]
    
    def emit(self, event: Event) -> List[Any]:
        """
        Emit an event to all registered handlers.
        
        Returns list of results from handlers (for debugging/testing).
        Handlers are called synchronously in registration order.
        """
        if not self._enabled:
            logger.debug(f"Event bus disabled, skipping: {event}")
            return []
        
        logger.info(f"Event: {event.name} | data={event.data}")
        
        results = []
        handlers = self._get_matching_handlers(event.name)
        
        for handler in handlers:
            try:
                result = handler(event)
                results.append(result)
            except Exception as e:
                failure = EventHandlerFailure(
                    event=event,
                    handler_name=handler.__name__,
                    error=e,
                )
                logger.exception(
                    "Error in handler %s for event %s (event_id=%s, source=%s): %s",
                    handler.__name__,
                    event.name,
                    event.id,
                    event.source,
                    e,
                )
                self._notify_failure_handlers(failure)

        return results

    def emit_async(self, event: Event) -> None:
        """
        Emit an event on a background pool.
        Fire-and-forget path for non-critical events.
        """
        if not self._enabled:
            return
        try:
            self._executor.submit(self.emit, event)
        except RuntimeError:
            # Fallback when shutting down.
            self.emit(event)
    
    def _get_matching_handlers(self, event_name: str) -> List[Callable]:
        """Get all handlers that match the event name (including wildcards)."""
        handlers = []
        
        # Exact match
        if event_name in self._handlers:
            handlers.extend(self._handlers[event_name])
        
        # Wildcard match (e.g., 'goal.*' matches 'goal.completed')
        parts = event_name.split('.')
        if len(parts) > 1:
            wildcard = f"{parts[0]}.*"
            if wildcard in self._handlers:
                handlers.extend(self._handlers[wildcard])
        
        # Global handlers
        if '*' in self._handlers:
            handlers.extend(self._handlers['*'])
        
        return handlers
    
    def disable(self):
        """Disable event emission (useful for testing/migrations)."""
        self._enabled = False
    
    def enable(self):
        """Re-enable event emission."""
        self._enabled = True
    
    def clear(self):
        """Remove all handlers (useful for testing)."""
        self._handlers.clear()
        self._failure_handlers.clear()

    def _notify_failure_handlers(self, failure: EventHandlerFailure) -> None:
        for handler in list(self._failure_handlers):
            try:
                handler(failure)
            except Exception as error:
                logger.exception(
                    "Error in failure handler %s for event %s (event_id=%s): %s",
                    getattr(handler, "__name__", repr(handler)),
                    failure.event.name,
                    failure.event.id,
                    error,
                )


# Global event bus instance
event_bus = EventBus()


# ============================================================================
# STANDARD EVENT NAMES
# ============================================================================

class Events:
    """Standard event name constants for type-safety and discoverability."""
    
    # Session events
    SESSION_CREATED = 'session.created'
    SESSION_UPDATED = 'session.updated'
    SESSION_COMPLETED = 'session.completed'
    SESSION_DELETED = 'session.deleted'
    
    # Goal events
    GOAL_CREATED = 'goal.created'
    GOAL_UPDATED = 'goal.updated'
    GOAL_COMPLETED = 'goal.completed'
    GOAL_UNCOMPLETED = 'goal.uncompleted'
    GOAL_DELETED = 'goal.deleted'
    GOAL_RESTORED = 'goal.restored'
    
    # Activity Instance events
    ACTIVITY_INSTANCE_CREATED = 'activity_instance.created'
    ACTIVITY_INSTANCE_DELETED = 'activity_instance.deleted'
    ACTIVITY_INSTANCE_UPDATED = 'activity_instance.updated'
    ACTIVITY_INSTANCE_ASSOCIATED = 'activity_instance.associated'
    ACTIVITY_INSTANCE_DISASSOCIATED = 'activity_instance.disassociated'
    ACTIVITY_INSTANCE_COMPLETED = 'activity_instance.completed'
    ACTIVITY_METRICS_UPDATED = 'activity_instance.metrics_updated'
    EVENT_HANDLER_FAILED = 'event.handler_failed'
    
    # Program events
    PROGRAM_CREATED = 'program.created'
    PROGRAM_UPDATED = 'program.updated'
    PROGRAM_DELETED = 'program.deleted'
    PROGRAM_COMPLETED = 'program.completed'
    PROGRAM_DAY_COMPLETED = 'program.day_completed'
    PROGRAM_DAY_STATUSES_UPDATED = 'program.day_statuses_updated'
    PROGRAM_DAY_SESSION_CREDIT_UPDATED = 'program.day_session_credit_updated'
    CALENDAR_PERIOD_CREATED = 'calendar_period.created'
    CALENDAR_PERIOD_UPDATED = 'calendar_period.updated'
    CALENDAR_PERIOD_DELETED = 'calendar_period.deleted'
    
    # Activity Definition events
    ACTIVITY_CREATED = 'activity.created'
    ACTIVITY_UPDATED = 'activity.updated'
    ACTIVITY_DELETED = 'activity.deleted'
    ACTIVITY_TAG_CREATED = 'activity_tag.created'
    ACTIVITY_TAG_UPDATED = 'activity_tag.updated'
    ACTIVITY_TAG_ARCHIVED = 'activity_tag.archived'
    ACTIVITY_TAG_RESTORED = 'activity_tag.restored'
    ACTIVITY_TAG_ASSIGNMENTS_UPDATED = 'activity_tag.assignments_updated'
    ACTIVITY_TAG_MERGED = 'activity_tag.merged'
    ACTIVITY_TAG_FAMILY_CREATED = 'activity_tag_family.created'
    ACTIVITY_TAG_FAMILY_UPDATED = 'activity_tag_family.updated'
    ACTIVITY_TAG_FAMILY_DELETED = 'activity_tag_family.deleted'
    ACTIVITY_PROGRESS_COMPARISON_UPDATED = 'activity_progress_comparison.updated'
    ACTIVITY_PROGRESS_CHART_UPDATED = 'activity_progress_chart.updated'

    # Circuit definition and execution events
    CIRCUIT_CREATED = 'circuit.created'
    CIRCUIT_UPDATED = 'circuit.updated'
    CIRCUIT_DELETED = 'circuit.deleted'
    CIRCUIT_RESTORED = 'circuit.restored'
    CIRCUIT_RUN_CREATED = 'circuit_run.created'
    CIRCUIT_RUN_DELETED = 'circuit_run.deleted'
    CIRCUIT_RUN_STARTED = 'circuit_run.started'
    CIRCUIT_RUN_COMPLETED = 'circuit_run.completed'
    CIRCUIT_RUN_TIMING_UPDATED = 'circuit_run.timing_updated'
    CIRCUIT_ROUND_ADDED = 'circuit_round.added'
    CIRCUIT_ROUND_DELETED = 'circuit_round.deleted'
    CIRCUIT_SCOPE_TAG_UPDATED = 'circuit_scope_tag.updated'
    ACTIVITY_SET_UPDATED = 'activity_set.updated'

    # Fractal Metric events
    FRACTAL_METRIC_CREATED = 'fractal_metric.created'
    FRACTAL_METRIC_UPDATED = 'fractal_metric.updated'
    FRACTAL_METRIC_DELETED = 'fractal_metric.deleted'
    
    # Activity Group events
    ACTIVITY_GROUP_CREATED = 'activity_group.created'
    ACTIVITY_GROUP_UPDATED = 'activity_group.updated'
    ACTIVITY_GROUP_DELETED = 'activity_group.deleted'
    
    # Block events
    PROGRAM_BLOCK_CREATED = 'program_block.created'
    PROGRAM_BLOCK_UPDATED = 'program_block.updated'
    PROGRAM_BLOCK_COMPLETED = 'program.block_completed'

    # Program Day events
    PROGRAM_DAY_CREATED = 'program_day.created'
    PROGRAM_DAY_UPDATED = 'program_day.updated'
    PROGRAM_DAY_DELETED = 'program_day.deleted'
    PROGRAM_DAY_SCHEDULED = 'program_day.scheduled'
    PROGRAM_DAY_MOVED = 'program_day.moved'
    PROGRAM_DAY_UNSCHEDULED = 'program_day.unscheduled'
    PROGRAM_SESSION_PLAN_SAVED = 'program_session_plan.saved'
    PROGRAM_SESSION_PLAN_RESET = 'program_session_plan.reset'

    # Association events
    GOAL_BLOCK_ASSOCIATED = 'goal.block_associated'
    GOAL_DAY_ASSOCIATED = 'goal.day_associated'

    # Session Template events
    SESSION_TEMPLATE_CREATED = 'session_template.created'
    SESSION_TEMPLATE_UPDATED = 'session_template.updated'
    SESSION_TEMPLATE_DELETED = 'session_template.deleted'

    # Note events
    NOTE_CREATED = 'note.created'
    NOTE_UPDATED = 'note.updated'
    NOTE_DELETED = 'note.deleted'
