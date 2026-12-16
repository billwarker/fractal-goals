import { canonicalTagName } from '../../utils/tagNames';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import styles from './ActivityTagEditor.module.css';

/** ActivityTagEditor's "Create a tag" row: a new name, or the existing tag it matches to add or restore. */
export default function TagCreator({ name, onNameChange, onCreate, nameMatch, isAssigned, disabled }) {
    return (
        <>
            <div className={styles.creator}>
                <Input
                    unstyled
                    aria-label="New tag name"
                    placeholder="Create a tag"
                    value={name}
                    onChange={(event) => onNameChange(event.target.value)}
                    onKeyDown={(event) => {
                        if (event.key === 'Enter') onCreate();
                    }}
                />
                <Button size="sm" onClick={onCreate} disabled={!canonicalTagName(name) || disabled}>
                    {!nameMatch ? 'Create' : nameMatch.archived ? 'Restore' : isAssigned ? 'Added' : 'Add'}
                </Button>
            </div>
            {nameMatch ? (
                <p className={styles.creatorHint} role="status">
                    {nameMatch.archived
                        ? `“${nameMatch.name}” is archived. Restore it to use it again.`
                        : `“${nameMatch.name}” already exists${isAssigned ? ' and is assigned.' : '. Add it instead of creating a copy.'}`}
                </p>
            ) : null}
        </>
    );
}
