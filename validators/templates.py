"""Session template validation schemas. Split from validators.py (audit P1-8).

Re-exported by the validators package __init__, so existing
`from validators import <Schema>` imports keep working.
"""
from typing import Optional, Any, Dict
from pydantic import BaseModel, Field, field_validator, ConfigDict
from .core import (
    MAX_NAME_LENGTH,
    MAX_DESCRIPTION_LENGTH,
    sanitize_string,
    validate_session_template_data,
)

class SessionTemplateCreateSchema(BaseModel):
    """Schema for creating a session template."""
    model_config = ConfigDict(str_strip_whitespace=True)
    
    name: str = Field(..., min_length=1, max_length=MAX_NAME_LENGTH)
    description: Optional[str] = Field(None, max_length=MAX_DESCRIPTION_LENGTH)
    template_data: Dict[str, Any] = Field(...)
    is_archived: Optional[bool] = False
    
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

    @field_validator('template_data')
    @classmethod
    def validate_template_data(cls, v: Dict[str, Any]) -> Dict[str, Any]:
        return validate_session_template_data(v)


class SessionTemplateFromSessionSchema(BaseModel):
    """Schema for creating a session template from a session."""
    model_config = ConfigDict(str_strip_whitespace=True)

    name: str = Field(..., min_length=1, max_length=MAX_NAME_LENGTH)
    # Off by default so clients that predate plans keep saving the activity list only.
    include_plan: bool = False

    @field_validator('name')
    @classmethod
    def sanitize_name(cls, v: str) -> str:
        return sanitize_string(v)


class SessionTemplateOverwriteSchema(BaseModel):
    """Schema for replacing a template's sections and activities with a session's."""
    session_id: str = Field(..., min_length=1)
    include_plan: bool = False
    # The revision the user saw; a newer one is refused rather than overwritten.
    expected_revision: int = Field(..., ge=1)


class SessionTemplateUpdateSchema(BaseModel):
    """Schema for updating a session template."""
    model_config = ConfigDict(str_strip_whitespace=True)

    name: Optional[str] = Field(None, min_length=1, max_length=MAX_NAME_LENGTH)
    description: Optional[str] = Field(None, max_length=MAX_DESCRIPTION_LENGTH)
    template_data: Optional[Dict[str, Any]] = None
    is_archived: Optional[bool] = None
    # The revision the content was edited from; a newer one is refused rather than overwritten.
    expected_revision: Optional[int] = Field(None, ge=1)

    @field_validator('name')
    @classmethod
    def sanitize_name(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        return sanitize_string(v)

    @field_validator('description')
    @classmethod
    def sanitize_description(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        return sanitize_string(v)

    @field_validator('template_data')
    @classmethod
    def validate_template_data(cls, v: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
        if v is None:
            return v
        return validate_session_template_data(v)
