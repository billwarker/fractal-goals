"""Goal and fractal validation schemas. Split from validators.py (audit P1-8).

Re-exported by the validators package __init__, so existing
`from validators import <Schema>` imports keep working.
"""
import re
from typing import Optional, List, Any, Dict, Literal
from pydantic import BaseModel, Field, field_validator, model_validator, ConfigDict
from .notes import NoteAttachmentSchema
from .core import (
    MAX_NAME_LENGTH,
    MAX_DESCRIPTION_LENGTH,
    VALID_PROGRESS_AGGREGATIONS,
    sanitize_string,
    parse_date_string,
)

# Must match ICON_SHAPES in client/src/utils/goalCharacteristics.js (checked by tests/unit/test_goal_level_icons.py).
GOAL_LEVEL_ICONS = frozenset({
    'circle', 'square', 'triangle', 'star', 'hexagon', 'diamond', 'twelve-point-star',
    'impossible-ring', 'cube-star', 'penrose-tribar', 'impossible-cube',
})

VALID_GOAL_TYPES = [
    'UltimateGoal', 'LongTermGoal', 'MidTermGoal', 'ShortTermGoal',
    'ImmediateGoal'
]

VALID_ROOT_GOAL_TYPES = [
    'UltimateGoal', 'LongTermGoal', 'MidTermGoal', 'ShortTermGoal'
]


class GoalCreateSchema(BaseModel):
    """Schema for creating a new goal."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    name: str = Field(..., min_length=1, max_length=MAX_NAME_LENGTH)
    type: str = Field(...)
    icon: Optional[str] = None
    description: Optional[str] = Field(None, max_length=MAX_DESCRIPTION_LENGTH)
    parent_id: Optional[str] = None
    deadline: Optional[str] = None
    started_at: Optional[str] = None
    completion_condition: Optional[Literal['activity_threshold', 'children', 'manual']] = None
    condition: Optional[Dict[str, Any]] = None
    inherit_parent_activities: Optional[bool] = False
    track_activities: Optional[bool] = True
    session_id: Optional[str] = None  # If provided, link goal to session
    activity_definition_id: Optional[str] = None
    
    @model_validator(mode='after')
    def validate_parent_type_constraints(self):
        return self
    
    @field_validator('name')
    @classmethod
    def sanitize_name(cls, v: str) -> str:
        return sanitize_string(v)
    
    @field_validator('description')
    @classmethod
    def sanitize_description(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        return sanitize_string(v)
    
    @field_validator('type')
    @classmethod
    def validate_goal_type(cls, v: str) -> str:
        if v not in VALID_GOAL_TYPES:
            raise ValueError(f"Invalid goal type. Must be one of: {', '.join(VALID_GOAL_TYPES)}")
        return v

    @field_validator('icon')
    @classmethod
    def validate_icon(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        if v not in GOAL_LEVEL_ICONS:
            raise ValueError(f"Icon must be one of: {', '.join(sorted(GOAL_LEVEL_ICONS))}")
        return v
    
    @field_validator('started_at')
    @classmethod
    def validate_started_at(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        try:
            parse_date_string(v.split('T')[0])
            return v
        except ValueError:
            raise ValueError("Invalid start date format. Use YYYY-MM-DD")

    @field_validator('deadline')
    @classmethod
    def validate_deadline(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        try:
            # Validate it can be parsed
            parse_date_string(v)
            return v
        except ValueError:
            raise ValueError("Invalid deadline format. Use YYYY-MM-DD")


class GoalCreateSequenceSchema(BaseModel):
    """The sequence a new goal starts in: every step in order, the new goal's own id among them."""
    track_id: Optional[str] = None  # Join this sequence; without it a new one is made.
    goal_ids: List[str] = Field(..., min_length=2, max_length=50)


class GoalCreateWithLinksSchema(GoalCreateSchema):
    """A new goal with its activities, groups and sequence, saved together or not at all.

    Separate from GoalCreateSchema, which the agent's strict create builds on.
    """
    activity_ids: Optional[List[str]] = Field(None, max_length=1000)
    group_ids: Optional[List[str]] = Field(None, max_length=500)
    sequence: Optional[GoalCreateSequenceSchema] = None


class GoalUpdateSchema(BaseModel):
    """Schema for updating an existing goal."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    name: Optional[str] = Field(None, min_length=1, max_length=MAX_NAME_LENGTH)
    icon: Optional[str] = None
    description: Optional[str] = Field(None, max_length=MAX_DESCRIPTION_LENGTH)
    deadline: Optional[str] = None
    parent_id: Optional[str] = None
    started_at: Optional[str] = None
    completion_condition: Optional[Literal['activity_threshold', 'children', 'manual']] = None
    condition: Optional[Dict[str, Any]] = None
    completed: Optional[bool] = None
    inherit_parent_activities: Optional[bool] = None
    track_activities: Optional[bool] = None
    progress_settings: Optional[Dict[str, Any]] = None
    # Review schedule: both cadence fields together (both null = use the level's cadence).
    review_cadence_value: Optional[int] = Field(None, ge=1, le=999)
    review_cadence_unit: Optional[Literal['days', 'weeks', 'months', 'years']] = None
    review_disabled: Optional[bool] = None
    review_deferred_until: Optional[str] = None
    # True dismisses the "add a completion note" prompt for the goal's current completion.
    completion_note_dismissed: Optional[bool] = None
    # Media on the description; ids of assets imported or uploaded into this fractal.
    attachments: Optional[list[NoteAttachmentSchema]] = Field(None, max_length=8)

    @model_validator(mode='after')
    def validate_review_cadence_pair(self):
        sent = self.model_fields_set
        if ('review_cadence_value' in sent) != ('review_cadence_unit' in sent) or (
            (self.review_cadence_value is None) != (self.review_cadence_unit is None)
        ):
            raise ValueError("Send review_cadence_value and review_cadence_unit together")
        return self

    @field_validator('review_deferred_until')
    @classmethod
    def validate_review_deferred_until(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        try:
            parse_date_string(v.split('T')[0])
            return v
        except ValueError:
            raise ValueError("Invalid review date format. Use YYYY-MM-DD")

    @field_validator('name')
    @classmethod
    def sanitize_name(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        return sanitize_string(v)

    @field_validator('icon')
    @classmethod
    def validate_icon(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        if v not in GOAL_LEVEL_ICONS:
            raise ValueError(f"Icon must be one of: {', '.join(sorted(GOAL_LEVEL_ICONS))}")
        return v

    @field_validator('description')
    @classmethod
    def sanitize_description(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        return sanitize_string(v)
    

    @field_validator('started_at')
    @classmethod
    def validate_started_at(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        try:
            parse_date_string(v.split('T')[0])
            return v
        except ValueError:
            raise ValueError("Invalid start date format. Use YYYY-MM-DD")

    @field_validator('deadline')
    @classmethod
    def validate_deadline(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == '':
            return None
        try:
            # Validate it can be parsed
            parse_date_string(v)
            return v
        except ValueError:
            raise ValueError("Invalid deadline format. Use YYYY-MM-DD")

    @field_validator('progress_settings')
    @classmethod
    def validate_progress_settings(cls, v: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
        if v is None:
            return None
        if not isinstance(v, dict):
            raise ValueError("progress_settings must be an object")

        # active_goal_window_days: the FlowTree's evidence window, set in Settings → This fractal
        # (normalizeActiveGoalWindowDays in client/src/hooks/useFlowTreeMetrics.js; 1–90 days).
        allowed_keys = {'enabled', 'default_aggregation', 'delta_display_mode', 'active_goal_window_days'}
        unknown_keys = sorted(set(v.keys()) - allowed_keys)
        if unknown_keys:
            raise ValueError(
                "progress_settings only supports: " + ', '.join(sorted(allowed_keys))
            )

        normalized: Dict[str, Any] = {}

        if 'enabled' in v:
            enabled = v.get('enabled')
            if not isinstance(enabled, bool):
                raise ValueError("progress_settings.enabled must be a boolean")
            normalized['enabled'] = enabled

        if 'active_goal_window_days' in v:
            days = v.get('active_goal_window_days')
            # The iPhone sends JSON numbers built from a Double, so 10.0 means 10.
            if isinstance(days, float) and days.is_integer():
                days = int(days)
            if isinstance(days, bool) or not isinstance(days, int) or not 1 <= days <= 90:
                raise ValueError("progress_settings.active_goal_window_days must be a whole number of days from 1 to 90")
            normalized['active_goal_window_days'] = days

        if 'delta_display_mode' in v:
            ddm = v.get('delta_display_mode')
            if ddm in (None, ''):
                normalized['delta_display_mode'] = None
            elif ddm in ('percent', 'absolute'):
                normalized['delta_display_mode'] = ddm
            else:
                raise ValueError("progress_settings.delta_display_mode must be 'percent' or 'absolute'")

        if 'default_aggregation' in v:
            default_aggregation = v.get('default_aggregation')
            if default_aggregation in (None, ''):
                normalized['default_aggregation'] = None
            elif isinstance(default_aggregation, str):
                candidate = default_aggregation.strip().lower()
                if candidate not in VALID_PROGRESS_AGGREGATIONS:
                    raise ValueError(
                        "progress_settings.default_aggregation must be one of: "
                        + ', '.join(sorted(VALID_PROGRESS_AGGREGATIONS))
                    )
                normalized['default_aggregation'] = candidate
            else:
                raise ValueError("progress_settings.default_aggregation must be a string or null")

        return normalized


class GoalCompletionUpdateSchema(BaseModel):
    """Schema for toggling or explicitly setting goal completion."""
    completed: Optional[bool] = None
    session_id: Optional[str] = None
    # Sequenced goals: whether completing resumes the next step / un-completing re-pauses it.
    begin_next: Optional[bool] = None
    pause_next: Optional[bool] = None


class GoalSequenceCreateSchema(BaseModel):
    """A new sequence of sibling goals, in order."""
    parent_goal_id: str = Field(..., min_length=1)
    goal_ids: List[str] = Field(..., min_length=2, max_length=50)


class GoalChartAttachSchema(BaseModel):
    """A saved analytics view to show on a goal."""
    dashboard_id: str = Field(..., min_length=1, max_length=80)


class GoalChartOrderSchema(BaseModel):
    """A goal's attached views, in display order."""
    dashboard_ids: List[str] = Field(default_factory=list, max_length=12)


class DashboardGoalsSchema(BaseModel):
    """The goals a saved analytics view shows on."""
    goal_ids: List[str] = Field(default_factory=list, max_length=200)


class GoalSequenceStepsSchema(BaseModel):
    """A sequence's steps, in order; fewer than two dissolves it."""
    goal_ids: List[str] = Field(default_factory=list, max_length=50)


class GoalPauseSchema(BaseModel):
    """Schema for toggling the paused state on a goal."""
    paused: bool = True


class GoalMoveSchema(BaseModel):
    """Schema for moving a goal under a new parent."""
    new_parent_id: str = Field(..., min_length=1)


class GoalConvertLevelSchema(BaseModel):
    """Schema for converting a goal to a different level."""
    level_id: str = Field(..., min_length=1)


class GoalConditionUpdateSchema(BaseModel):
    """Schema for setting how a goal completes."""
    completion_condition: Literal['activity_threshold', 'children', 'manual']
    condition: Optional[Dict[str, Any]] = None


class GoalConditionPreviewSchema(BaseModel):
    """An unsaved activity threshold to evaluate against a goal's evidence."""
    condition: Dict[str, Any]


class GoalAssociationBatchSchema(BaseModel):
    """Schema for replacing both direct activity and group associations for a goal."""
    activity_ids: List[str] = Field(default_factory=list)
    group_ids: List[str] = Field(default_factory=list)


class FractalCreateSchema(BaseModel):
    """Schema for creating a new fractal (root goal)."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    name: str = Field(..., min_length=1, max_length=MAX_NAME_LENGTH)
    type: Optional[str] = Field('UltimateGoal')
    description: Optional[str] = Field(None, max_length=MAX_DESCRIPTION_LENGTH)
    deadline: Optional[str] = None
    level_styles: Optional[Dict[str, Dict[str, Any]]] = None
    
    @field_validator('name')
    @classmethod
    def sanitize_name(cls, v: str) -> str:
        return sanitize_string(v)
    
    @field_validator('type')
    @classmethod
    def validate_root_type(cls, v: Optional[str]) -> str:
        if v is None:
            return 'UltimateGoal'
        if v not in VALID_ROOT_GOAL_TYPES:
            raise ValueError(f"Invalid root goal type. Must be one of: {', '.join(VALID_ROOT_GOAL_TYPES)}")
        return v

    @field_validator('deadline')
    @classmethod
    def validate_deadline(cls, v: Optional[str]) -> Optional[str]:
        if not v:
            return None
        parse_date_string(v)
        return v

    @field_validator('level_styles')
    @classmethod
    def validate_level_styles(cls, v: Optional[Dict[str, Dict[str, Any]]]) -> Optional[Dict[str, Dict[str, Any]]]:
        if v is None:
            return None
        if set(v) != set(VALID_ROOT_GOAL_TYPES):
            raise ValueError('level_styles must contain exactly the four root goal types')
        normalized = {}
        for goal_type, style in v.items():
            if set(style) != {'color', 'secondary_color', 'icon'}:
                raise ValueError('Each level style requires color, secondary_color, and icon')
            if not isinstance(style['color'], str) or not re.fullmatch(r'#[0-9a-fA-F]{6}', style['color']):
                raise ValueError('Each primary color must be a six-digit hex color')
            secondary = style['secondary_color']
            if secondary is not None and (not isinstance(secondary, str) or not re.fullmatch(r'#[0-9a-fA-F]{6}', secondary)):
                raise ValueError('Each secondary color must be null or a six-digit hex color')
            if style['icon'] not in GOAL_LEVEL_ICONS:
                raise ValueError('Unsupported goal level icon')
            normalized[goal_type] = {'color': style['color'].lower(), 'secondary_color': secondary.lower() if secondary else None, 'icon': style['icon']}
        return normalized
