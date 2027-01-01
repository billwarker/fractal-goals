import React from 'react';
import { Link } from 'react-router-dom';

import Button from '../atoms/Button';
import GoalIcon from '../atoms/GoalIcon';
import GoalDueText from '../goals/GoalDueText';
import ActivityTagBadges from '../common/ActivityTagBadges';
import SessionTemplateNameBadge from '../common/SessionTemplateNameBadge';
import { useCanEdit } from '../../support/supportSession';
import { formatLiteralDate } from '../../utils/dateUtils';
import { formatDueDate } from '../../utils/goalDueFormat';
import { quickSessionWithActivitiesPath } from '../../utils/programDayRules';
import { sortProgramDays } from '../../utils/programViewModel';
import LoadingState from '../common/LoadingState';
import ProgramDateNotes from './ProgramDateNotes';
import ProgramDayScheduleActions from './ProgramDayScheduleActions';
import ProgramDayPeriodBanner from './ProgramDayPeriodBanner';
import ProgramDayStatusMark from './ProgramDayStatusMark';
import ProgramDaySessionRow from './ProgramDaySessionRow';
import ProgramDayStatusMenu from './ProgramDayStatusMenu';
import styles from './ProgramSidePane.module.css';

const NO_DAY_GOALS = { due: [], completed: [], reviews: [] };

function ProgramDayPlanCard({ date, program, onScheduleDay, onCreateDay }) {
    const days = sortProgramDays(program?.days || []);
    return (
        <section className={styles.card}>
            <h3>Plan this day</h3>
            <p className={styles.explainer}>Schedule one of this program’s days here, or create a new one on this date.</p>
            <div className={styles.actionList}>
                {days.map((day) => (
                    <Button unstyled key={day.id} type="button" onClick={() => onScheduleDay?.(date, day)}>
                        Schedule {day.name || 'program day'}
                    </Button>
                ))}
                <Button unstyled type="button" onClick={() => onCreateDay?.(date)}>
                    New program day
                </Button>
            </div>
        </section>
    );
}

/** One kind of goal badge on this date; `meta` is a row's second line, `action` what follows it. */
function DayGoalsCard({ title, label, rows, onGoalClick, meta, action }) {
    if (!rows.length) return null;
    return (
        <section className={styles.card} aria-label={label}>
            <div className={styles.cardTitle}><h3>{title}</h3></div>
            <div className={styles.dayGoalList}>
                {rows.map(({ goal, icon }) => (
                    <div key={goal.id} className={styles.dayGoalRow}>
                        <Button unstyled type="button" className={styles.dayGoal} onClick={() => onGoalClick?.(goal)}>
                            <GoalIcon
                                shape={icon?.shape || 'circle'}
                                color={icon?.color || 'var(--color-brand-primary)'}
                                secondaryColor={icon?.secondaryColor}
                                isSmart={icon?.isSmart}
                                size={16}
                            />
                            <span className={styles.dayGoalText}>
                                <span className={styles.dayGoalName}>{goal.name || goal.attributes?.name}</span>
                                <span className={styles.dayGoalMeta}>{meta(goal)}</span>
                            </span>
                        </Button>
                        {action?.(goal)}
                    </div>
                ))}
            </div>
        </section>
    );
}

/** A card for each kind of goal badge the calendar shows on this date: due, completed, and up for review. */
function DayGoalCards({ dayGoals, date, today, onGoalClick, onReviewGoal }) {
    const canEdit = useCanEdit();
    const reviewable = canEdit && Boolean(onReviewGoal) && date <= today;
    return (
        <>
            <DayGoalsCard
                title="Goals due"
                label="Goals due on this date"
                rows={dayGoals.due}
                onGoalClick={onGoalClick}
                meta={(goal) => <GoalDueText deadline={goal.deadline ?? goal.attributes?.deadline} today={today} />}
            />
            <DayGoalsCard
                title="Goals completed"
                label="Goals completed on this date"
                rows={dayGoals.completed}
                onGoalClick={onGoalClick}
                meta={() => <span className={styles.dayGoalCompleted}>Completed</span>}
            />
            <DayGoalsCard
                title="Goal reviews"
                label="Goal reviews on this date"
                rows={dayGoals.reviews}
                onGoalClick={onGoalClick}
                meta={() => (date <= today ? 'Review due' : `Review on ${formatDueDate(date, today)}`)}
                action={reviewable ? (goal) => (
                    <Button
                        size="sm"
                        className={styles.dayGoalReview}
                        aria-label={`Review ${goal.name || goal.attributes?.name}`}
                        onClick={() => onReviewGoal(goal)}
                    >Review</Button>
                ) : undefined}
            />
        </>
    );
}

function occurrenceBlockLabel(block) {
    if (!block) return null;
    return block.week_index ? `${block.name} · Week ${block.week_index}` : block.name;
}

function StartActions({ rootId, program, occurrence, date, sessionsById }) {
    const outstandingTemplates = occurrence.templates.filter((template) => template.status !== 'completed');
    if (!outstandingTemplates.length) return null;
    return (
        <div className={styles.startList}>
            {outstandingTemplates.map((template) => {
                const activeCredit = occurrence.credits.find((credit) => (
                    String(credit.template_id) === String(template.id)
                    && sessionsById.get(String(credit.session_id))?.completed === false
                ));
                return (
                    <Link
                        className={styles.startAction}
                        key={template.id}
                        aria-label={`${activeCredit ? 'Continue' : 'Start'} ${template.name}`}
                        to={activeCredit
                            ? `/${rootId}/session/${activeCredit.session_id}`
                            : `/${rootId}/create-session?program_id=${encodeURIComponent(program.id)}&program_day_id=${encodeURIComponent(occurrence.program_day_id)}&date=${date}&template_id=${encodeURIComponent(template.id)}`}
                    >
                        <span className={styles.startVerb}>{activeCredit ? 'Continue' : 'Start'}</span>
                        <SessionTemplateNameBadge name={template.name} color={template.color} size="sm" wrap />
                    </Link>
                );
            })}
        </div>
    );
}

/** The activities a day asks for, each ticked once done in any session that date. */
function DayActivities({ rootId, occurrence, date, today }) {
    const activities = occurrence.activities || [];
    if (!activities.length) return null;
    const pending = activities.filter((activity) => activity.status !== 'completed' && !activity.activity_deleted);
    return (
        <div className={styles.activityGroup}>
            <ul className={styles.activityList} aria-label={`Activities for ${occurrence.name}`}>
                {activities.map((activity) => {
                    const done = activity.status === 'completed';
                    const name = activity.activity_deleted ? 'Deleted activity' : activity.activity_name;
                    return (
                        <li key={activity.id} className={done ? styles.activityDone : undefined}>
                            <span aria-hidden="true">{done ? '✓' : '○'}</span>
                            <span>{name}</span>
                            <ActivityTagBadges tags={activity.tags} ariaLabel={`Tags required for ${name}`} />
                            <span className={styles.activityMeta}>
                                {done ? 'Done' : activity.is_required ? 'Required' : 'Optional'}
                            </span>
                        </li>
                    );
                })}
            </ul>
            {date === today && pending.length ? (
                <Link
                    className={styles.quietAction}
                    to={quickSessionWithActivitiesPath(rootId, pending.map((activity) => activity.activity_definition_id))}
                >Log in a quick session</Link>
            ) : null}
        </div>
    );
}

export default function ProgramDayPane({
    rootId, date, today, query, program, dayGoals = NO_DAY_GOALS, onReviewGoal,
    onScheduleDay, onUnscheduleDay, onMoveDay, onCreateDay,
    moveDraft, onMoveDraftChange,
    goals = [], onGoalClick, getGoalIcon, getGoalColor, getGoalSecondaryColor,
    timezone = 'UTC',
    onSetDayStatus,
    dayStatusUpdating = false,
    onSetSessionCredit,
    sessionCreditUpdating = false,
    onEditPeriod,
    onEditPlan,
}) {
    const detail = query.data?.detail;
    // Goal badges can fall on any date, so their cards never wait on the day's own details.
    const goalCards = Object.values(dayGoals).some((rows) => rows.length) ? (
        <DayGoalCards dayGoals={dayGoals} date={date} today={today} onGoalClick={onGoalClick} onReviewGoal={onReviewGoal} />
    ) : null;
    const withGoalCards = (content) => (goalCards ? <div className={styles.scopedContent}>{content}{goalCards}</div> : content);
    if (query.isLoading && !detail) return withGoalCards(<LoadingState label="Loading day details…" />);
    if (query.error) return withGoalCards(<div className={styles.state} role="alert">Day details could not be loaded. <Button unstyled type="button" onClick={() => query.refetch()}>Retry</Button></div>);
    if (!detail) return withGoalCards(<div className={styles.state}>No program schedule on {formatLiteralDate(date)}.</div>);

    const observed = date <= today;
    const sessions = detail.sessions || [];
    const sessionsById = new Map(sessions.map((session) => [String(session.id), session]));
    const creditedSessionIds = new Set(sessions
        .filter((session) => session.relation === 'credited')
        .map((session) => String(session.id)));
    const uncreditedSessions = sessions.filter((session) => !creditedSessionIds.has(String(session.id)));
    const dayRequirements = detail.requirements;
    const periods = query.data?.periods || [];
    const excusingPeriod = detail.status_source === 'period'
        ? periods.find((period) => period.id === query.data?.days?.[0]?.period_id) || null
        : null;
    const renderSession = (session) => (
        <ProgramDaySessionRow
            key={session.id}
            rootId={rootId}
            session={session}
            timezone={timezone}
            canEditCredits={detail.can_edit_credits}
            pending={sessionCreditUpdating}
            onSetCredit={(target, disposition, templateId) => onSetSessionCredit?.(target, disposition, templateId)}
        />
    );

    return (
        <div className={styles.scopedContent}>
            {periods.map((period) => (
                <ProgramDayPeriodBanner
                    key={period.id}
                    period={period}
                    excused={period.id === excusingPeriod?.id}
                    metWhileAway={detail.state === 'scheduled_met' && detail.scheduled}
                    onEdit={onEditPeriod}
                />
            ))}
            {detail.occurrences.map((occurrence, index) => {
                const requirements = occurrence.requirements;
                const occurrenceSessionIds = [...new Set(occurrence.credits.map((credit) => String(credit.session_id)))];
                const occurrenceSessions = occurrenceSessionIds
                    .map((sessionId) => sessionsById.get(sessionId))
                    .filter(Boolean);
                const occurrenceGoalIds = new Set(occurrence.goal_ids.map(String));
                const occurrenceGoals = goals.filter((goal) => occurrenceGoalIds.has(String(goal.id)));
                return (
                    <section className={styles.card} key={occurrence.occurrence_key}>
                        <div className={styles.cardHeading}>
                            <div className={styles.cardTitle}>
                                {occurrence.block ? (
                                    <small style={{ color: occurrence.block.color || undefined }}>
                                        {occurrenceBlockLabel(occurrence.block)}
                                    </small>
                                ) : null}
                                <div className={styles.programDayTitleLine}>
                                    <h3>{occurrence.name}</h3>
                                    {index === 0 && detail.scheduled ? (
                                        <ProgramDayStatusMenu
                                            periodName={excusingPeriod?.name}
                                            name={occurrence.name}
                                            date={date}
                                            today={today}
                                            state={detail.state}
                                            manualStatus={detail.manual_status}
                                            occurrenceCount={detail.occurrences.length}
                                            pending={dayStatusUpdating}
                                            onSetStatus={onSetDayStatus}
                                        />
                                    ) : null}
                                    {index > 0 && (requirements.requirements_met || (date < today && !detail.manual_status)) ? (
                                        <ProgramDayStatusMark
                                            status={requirements.requirements_met ? 'complete' : 'missed'}
                                            label={`${occurrence.name}: ${requirements.requirements_met ? 'requirements met' : 'missed'}`}
                                        />
                                    ) : null}
                                </div>
                            </div>
                        </div>
                        <p className={styles.explainer}>
                            {occurrence.activities?.length
                                ? `${requirements.completed_item_count} of ${requirements.item_count} sessions and activities completed.`
                                : `${requirements.completed_template_ids.length} of this definition’s templates completed.`}
                        </p>
                        {index === 0 && dayRequirements ? (
                            <p className={styles.explainer}>
                                {dayRequirements.completed_item_count ?? dayRequirements.completed_template_ids.length} completed; {dayRequirements.required_item_count ?? dayRequirements.required_template_ids.length} required
                                {dayRequirements.completion_min_templates ? `; ${dayRequirements.completion_min_templates} needed to meet this day` : ''}.
                            </p>
                        ) : null}
                        <DayActivities rootId={rootId} occurrence={occurrence} date={date} today={today} />
                        {!requirements.requirements_met && date === today ? (
                            <StartActions
                                rootId={rootId}
                                program={program}
                                occurrence={occurrence}
                                date={date}
                                sessionsById={sessionsById}
                            />
                        ) : null}
                        {observed && occurrenceSessions.length ? (
                            <div className={styles.sessionList} aria-label={`Sessions counted toward ${occurrence.name}`}>
                                {occurrenceSessions.map(renderSession)}
                            </div>
                        ) : null}
                        {index === 0 && observed && uncreditedSessions.length ? (
                            <div className={styles.offPlanGroup} role="group" aria-labelledby={`${occurrence.occurrence_key}-off-plan`}>
                                <h4 id={`${occurrence.occurrence_key}-off-plan`}>Off-plan sessions</h4>
                                <p className={styles.explainer}>
                                    These don’t count toward this day unless you count them as a scheduled template.
                                </p>
                                <div className={styles.sessionList}>{uncreditedSessions.map(renderSession)}</div>
                            </div>
                        ) : null}
                        {onEditPlan && occurrence.templates.length ? (
                            <Button
                                unstyled
                                type="button"
                                className={styles.quietAction}
                                onClick={() => onEditPlan(occurrence.program_day_id, date)}
                            >{date < today ? 'View plan' : 'Edit plan'}</Button>
                        ) : null}
                        {occurrence.definition_note ? <p className={styles.note}><strong>Schedule note:</strong> {occurrence.definition_note}</p> : null}
                        <ProgramDayScheduleActions
                            key={`${program.id}:${occurrence.program_day_id}:${date}`}
                            program={program}
                            dayId={occurrence.program_day_id}
                            date={date}
                            onMoveDay={onMoveDay}
                            moveDraft={moveDraft}
                            onMoveDraftChange={onMoveDraftChange}
                            onUnscheduleDay={onUnscheduleDay}
                        />
                        {occurrenceGoals.length ? (
                            <div className={styles.goalList} aria-label="Goals for this day">
                                {occurrenceGoals.map((goal) => {
                                    const type = goal.type || goal.attributes?.type;
                                    return (
                                        <Button unstyled key={goal.id} type="button" onClick={() => onGoalClick?.(goal)}>
                                            <GoalIcon
                                                shape={goal?.icon || goal?.attributes?.icon || getGoalIcon?.(type) || 'circle'}
                                                color={getGoalColor?.(type) || 'var(--color-brand-primary)'}
                                                secondaryColor={getGoalSecondaryColor?.(type)}
                                                size={18}
                                            />
                                            <span>{goal.name || goal.attributes?.name}</span>
                                        </Button>
                                    );
                                })}
                            </div>
                        ) : null}
                    </section>
                );
            })}
            {observed && !detail.occurrences.length && uncreditedSessions.length ? (
                <section className={styles.card}>
                    <h3>Sessions</h3>
                    <div className={styles.sessionList}>{uncreditedSessions.map(renderSession)}</div>
                </section>
            ) : null}
            {date < today && !detail.occurrences.length && !sessions.length ? (
                <p className={styles.state}>No sessions logged on this day.</p>
            ) : null}
            {/* A date holds one program day, so planning is offered only on free upcoming dates. */}
            {date >= today && !detail.occurrences.length ? (
                <ProgramDayPlanCard
                    date={date}
                    program={program}
                    onScheduleDay={onScheduleDay}
                    onCreateDay={onCreateDay}
                />
            ) : null}
            {detail.sessions_page?.has_more ? (
                <Button
                    unstyled
                    className={styles.primaryAction}
                    disabled={query.isFetchingNextPage}
                    onClick={() => query.fetchNextPage()}
                >
                    {query.isFetchingNextPage ? 'Loading…' : 'Load more sessions'}
                </Button>
            ) : null}
            {goalCards}
            <ProgramDateNotes rootId={rootId} programId={program.id} notes={detail.notes} />
        </div>
    );
}
