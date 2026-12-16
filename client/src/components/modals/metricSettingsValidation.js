// Manage Metrics' form checks: predefined values parsed from text, and a metric's settings validated together.

export function parsePredefinedValues(str) {
    if (!str || !str.trim()) return null;
    const parts = str.split(',').map((s) => s.trim()).filter(Boolean);
    const nums = parts.map(Number);
    if (nums.some(isNaN)) return null;
    return nums;
}

function numbersEqual(left, right) {
    return Math.abs(Number(left) - Number(right)) < 0.000001;
}

function isIntegerMetricValue(inputType, value) {
    return inputType !== 'integer' || Number.isInteger(Number(value));
}

export function validateMetricSettings({ inputType, defaultValue, predefinedValues, minValue, maxValue }) {
    if (minValue != null && maxValue != null && minValue > maxValue) {
        return 'Min value cannot be greater than max value.';
    }

    const valuesToCheck = [
        ['Default value', defaultValue],
        ['Min value', minValue],
        ['Max value', maxValue],
        ...(predefinedValues || []).map((value, index) => [`Predefined value ${index + 1}`, value]),
    ];

    for (const [label, value] of valuesToCheck) {
        if (value == null) continue;
        if (!isIntegerMetricValue(inputType, value)) {
            return `${label} must be a whole number for integer metrics.`;
        }
        if (inputType === 'duration' && Number(value) < 0) {
            return `${label} cannot be negative for duration metrics.`;
        }
    }

    if (defaultValue != null) {
        if (minValue != null && defaultValue < minValue) {
            return 'Default value cannot be less than min value.';
        }
        if (maxValue != null && defaultValue > maxValue) {
            return 'Default value cannot be greater than max value.';
        }
    }

    if (predefinedValues?.length) {
        const uniqueValues = new Set(predefinedValues.map((value) => Number(value).toFixed(6)));
        if (uniqueValues.size !== predefinedValues.length) {
            return 'Predefined values cannot contain duplicates.';
        }

        for (const value of predefinedValues) {
            if (minValue != null && value < minValue) {
                return 'Predefined values cannot be less than min value.';
            }
            if (maxValue != null && value > maxValue) {
                return 'Predefined values cannot be greater than max value.';
            }
        }

        if (defaultValue != null && !predefinedValues.some((value) => numbersEqual(value, defaultValue))) {
            return 'Default value must be one of the predefined values.';
        }
        if (minValue != null && !predefinedValues.some((value) => numbersEqual(value, minValue))) {
            return 'Min value must be included in the predefined values.';
        }
        if (maxValue != null && !predefinedValues.some((value) => numbersEqual(value, maxValue))) {
            return 'Max value must be included in the predefined values.';
        }
    }

    return null;
}
