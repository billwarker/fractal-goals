"""Rewrite docs/api/openapi.json into the dialect swift-openapi-generator reads.

Pydantic writes an optional value as ``anyOf: [X, {type: null}]``, which the generator can't decode.
Each one becomes plain ``X``, no longer required: Swift then decodes a null or a missing key as nil.
Nothing else changes, so the generated types say exactly what the server's contract says.
"""
import json
import sys

NULL = {'type': 'null'}


def _without_null(schema):
    """X for anyOf [X, null]; None when the schema isn't nullable that way."""
    options = schema.get('anyOf')
    if not isinstance(options, list) or NULL not in options:
        return None
    rest = [option for option in options if option != NULL]
    single = dict(rest[0]) if len(rest) == 1 else {'anyOf': rest}
    for key, value in schema.items():
        if key != 'anyOf':
            single.setdefault(key, value)
    return single


def rewrite(node):
    if isinstance(node, list):
        return [rewrite(item) for item in node]
    if not isinstance(node, dict):
        return node
    node = {key: rewrite(value) for key, value in node.items()}
    unwrapped = _without_null(node)
    if unwrapped is not None:
        node = unwrapped
        node['x-nullable'] = True
    properties = node.get('properties')
    if isinstance(properties, dict) and isinstance(node.get('required'), list):
        node['required'] = [name for name in node['required'] if not properties.get(name, {}).get('x-nullable')]
    return node


def strip_marks(node):
    if isinstance(node, list):
        return [strip_marks(item) for item in node]
    if isinstance(node, dict):
        return {key: strip_marks(value) for key, value in node.items() if key != 'x-nullable'}
    return node


if __name__ == '__main__':
    source, target = sys.argv[1], sys.argv[2]
    with open(source, encoding='utf-8') as handle:
        spec = json.load(handle)
    with open(target, 'w', encoding='utf-8') as handle:
        json.dump(strip_marks(rewrite(spec)), handle, indent=1, sort_keys=True)
