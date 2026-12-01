import React from 'react';

import { useActivityTagCatalog } from '../../../../hooks/useActivityTagCatalog';
import { GROUP_DIMENSION_LABELS, normalizeGroupBy } from '../../../../utils/analyticsGroupBy';
import Select from '../../../atoms/Select';
import styles from './GroupByControl.module.css';

/**
 * "Group by" for charts that declare `capabilities.groupBy`: one of those dimensions, and for tags,
 * optionally one tag family (a series per tag in it, plus Untagged).
 */
export default function GroupByControl({ context, dimensions }) {
    const groupBy = normalizeGroupBy(context.visualizationState.groupBy, dimensions);
    const { data: catalog } = useActivityTagCatalog(!context.hideGroupBy && groupBy?.dimension === 'tag' ? context.rootId : null);
    if (context.hideGroupBy || !dimensions?.length) return null;
    const families = catalog.families || [];
    return (
        <>
            <label className={`sessions-query-field ${styles.inlineBlock1}`}>
                <span>Group by</span>
                <Select unstyled
                    value={groupBy?.dimension || ''}
                    onChange={(event) => context.updateVisualizationState({
                        groupBy: event.target.value ? { dimension: event.target.value } : null,
                    })}
                >
                    <option value="">Nothing</option>
                    {dimensions.map((dimension) => (
                        <option key={dimension} value={dimension}>{GROUP_DIMENSION_LABELS[dimension]}</option>
                    ))}
                </Select>
            </label>
            {groupBy?.dimension === 'tag' && families.length > 0 ? (
                <label className={`sessions-query-field ${styles.inlineBlock2}`}>
                    <span>Tag family</span>
                    <Select unstyled
                        value={groupBy.familyId || ''}
                        onChange={(event) => context.updateVisualizationState({
                            groupBy: { dimension: 'tag', familyId: event.target.value || null },
                        })}
                    >
                        <option value="">Any tag</option>
                        {families.map((family) => <option key={family.id} value={family.id}>{family.name}</option>)}
                    </Select>
                </label>
            ) : null}
        </>
    );
}
