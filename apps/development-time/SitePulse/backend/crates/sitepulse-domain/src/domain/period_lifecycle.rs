//! Billing month transition rules (LC-1–LC-3, T1–T7).

use thiserror::Error;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PeriodState {
    Draft,
    Open,
    Closed,
    Reopened,
    Locked,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PeriodTransition {
    Accrue,
    Close,
    Review,
    RequestReopen,
    ApproveReopen,
    Reclose,
    Lock,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
#[error("The billing month transition is not allowed")]
pub struct TransitionError;

impl PeriodState {
    /// Applies exactly one documented T1–T7 command and returns the new month state.
    pub fn transition(self, command: PeriodTransition) -> Result<Self, TransitionError> {
        match (self, command) {
            (Self::Draft, PeriodTransition::Accrue) => Ok(Self::Open),
            (Self::Open, PeriodTransition::Close) => Ok(Self::Closed),
            (Self::Closed, PeriodTransition::Review | PeriodTransition::RequestReopen) => {
                Ok(Self::Closed)
            }
            (Self::Closed, PeriodTransition::ApproveReopen) => Ok(Self::Reopened),
            (Self::Reopened, PeriodTransition::Reclose) => Ok(Self::Closed),
            (Self::Closed, PeriodTransition::Lock) => Ok(Self::Locked),
            _ => Err(TransitionError),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum PeriodReviewStatus {
    #[default]
    AwaitingReview,
    Reviewed,
    FindingRaised,
    FindingResolved,
}

impl PeriodReviewStatus {
    pub fn transition(self, next: Self) -> Result<Self, TransitionError> {
        match (self, next) {
            (Self::AwaitingReview, Self::Reviewed | Self::FindingRaised)
            | (Self::FindingRaised, Self::FindingResolved)
            | (Self::FindingResolved, Self::Reviewed | Self::FindingRaised)
            | (Self::Reviewed, Self::FindingRaised) => Ok(next),
            _ => Err(TransitionError),
        }
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::AwaitingReview => "AWAITING_REVIEW",
            Self::Reviewed => "REVIEWED",
            Self::FindingRaised => "FINDING_RAISED",
            Self::FindingResolved => "FINDING_RESOLVED",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "AWAITING_REVIEW" => Some(Self::AwaitingReview),
            "REVIEWED" => Some(Self::Reviewed),
            "FINDING_RAISED" => Some(Self::FindingRaised),
            "FINDING_RESOLVED" => Some(Self::FindingResolved),
            _ => None,
        }
    }
}

/// One audit board member's vote on a monthly period review (RL-5).
///
/// The vote holds the review status the member asks for. A member asking for
/// `REVIEWED` approves the month; a member asking for `FINDING_RAISED` dissents
/// with the written note RL-5 records. Each member holds exactly one vote, and a
/// later vote replaces the earlier one.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PeriodBoardVote {
    pub user_id: String,
    pub target: PeriodReviewStatus,
    pub note: Option<String>,
}

/// The outcome a round of board votes reaches, and the note recorded for it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppliedBoardReview {
    pub status: PeriodReviewStatus,
    /// The first written note among the members who asked for `status`.
    pub note: Option<String>,
}

/// The board round after one member votes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BoardReviewPlan {
    /// One vote per member, the caller's replacing an earlier vote of theirs.
    /// When `applied` is set this is the round that reached its outcome, so the
    /// caller records it and then clears the stored round.
    pub votes: Vec<PeriodBoardVote>,
    pub applied: Option<AppliedBoardReview>,
}

/// RL-5: applies the audit board rule to a monthly review vote.
///
/// A single auditor votes alone and the review changes at once. On a
/// multi-member board the review changes only when one outcome reaches a
/// majority (`> board_size / 2`), or every member when the site requires
/// unanimity. A vote for an outcome the current status cannot move to is
/// refused before it is counted.
pub fn plan_board_review(
    current: PeriodReviewStatus,
    board_size: usize,
    unanimity: bool,
    votes: &[PeriodBoardVote],
    caller_vote: PeriodBoardVote,
) -> Result<BoardReviewPlan, TransitionError> {
    current.transition(caller_vote.target)?;
    let board_size = board_size.max(1);
    let mut round: Vec<PeriodBoardVote> = votes
        .iter()
        .filter(|vote| !super::ids::same_id(&vote.user_id, &caller_vote.user_id))
        .cloned()
        .collect();
    round.push(caller_vote);
    let applied = [
        PeriodReviewStatus::Reviewed,
        PeriodReviewStatus::FindingRaised,
        PeriodReviewStatus::FindingResolved,
    ]
    .into_iter()
    .find(|target| {
        let count = round.iter().filter(|vote| vote.target == *target).count();
        if unanimity {
            count >= board_size
        } else {
            count * 2 > board_size
        }
    })
    .map(|status| {
        let note = round
            .iter()
            .filter(|vote| vote.target == status)
            .find_map(|vote| vote.note.clone().filter(|note| !note.trim().is_empty()));
        AppliedBoardReview { status, note }
    });
    Ok(BoardReviewPlan {
        votes: round,
        applied,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    // covers: SC-07-12-38
    fn only_t1_through_t7_are_allowed_for_each_month_state() {
        let cases = [
            (
                PeriodState::Draft,
                PeriodTransition::Accrue,
                PeriodState::Open,
            ),
            (
                PeriodState::Open,
                PeriodTransition::Close,
                PeriodState::Closed,
            ),
            (
                PeriodState::Closed,
                PeriodTransition::Review,
                PeriodState::Closed,
            ),
            (
                PeriodState::Closed,
                PeriodTransition::RequestReopen,
                PeriodState::Closed,
            ),
            (
                PeriodState::Closed,
                PeriodTransition::ApproveReopen,
                PeriodState::Reopened,
            ),
            (
                PeriodState::Reopened,
                PeriodTransition::Reclose,
                PeriodState::Closed,
            ),
            (
                PeriodState::Closed,
                PeriodTransition::Lock,
                PeriodState::Locked,
            ),
        ];
        for (state, command, expected) in cases {
            assert_eq!(state.transition(command), Ok(expected));
        }
        for state in [
            PeriodState::Draft,
            PeriodState::Open,
            PeriodState::Closed,
            PeriodState::Reopened,
            PeriodState::Locked,
        ] {
            for command in [
                PeriodTransition::Accrue,
                PeriodTransition::Close,
                PeriodTransition::Review,
                PeriodTransition::RequestReopen,
                PeriodTransition::ApproveReopen,
                PeriodTransition::Reclose,
                PeriodTransition::Lock,
            ] {
                if !cases.iter().any(|(valid_state, valid_command, _)| {
                    *valid_state == state && *valid_command == command
                }) {
                    assert_eq!(state.transition(command), Err(TransitionError));
                }
            }
        }
    }

    fn vote(user: &str, target: PeriodReviewStatus, note: Option<&str>) -> PeriodBoardVote {
        PeriodBoardVote {
            user_id: user.to_string(),
            target,
            note: note.map(ToString::to_string),
        }
    }

    #[test]
    // covers: SC-07-25-09
    fn a_three_member_board_changes_a_month_review_only_on_a_majority() {
        let first = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &[],
            vote("auditor-1", PeriodReviewStatus::Reviewed, Some("checked")),
        )
        .expect("a legal vote");
        assert_eq!(first.applied, None);
        assert_eq!(first.votes.len(), 1);

        let applied = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &first.votes,
            vote("auditor-2", PeriodReviewStatus::Reviewed, None),
        )
        .expect("a legal vote");
        assert_eq!(
            applied.applied,
            Some(AppliedBoardReview {
                status: PeriodReviewStatus::Reviewed,
                note: Some("checked".to_string()),
            })
        );
        assert_eq!(applied.votes.len(), 2);
    }

    #[test]
    // covers: SC-07-25-10
    fn a_unanimity_site_waits_for_every_member_and_ignores_a_split_vote() {
        let one = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            true,
            &[],
            vote("auditor-1", PeriodReviewStatus::Reviewed, None),
        )
        .expect("a legal vote");
        assert_eq!(one.applied, None);

        let two = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            true,
            &one.votes,
            vote("auditor-2", PeriodReviewStatus::Reviewed, None),
        )
        .expect("a legal vote");
        assert_eq!(two.applied, None);

        let split = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            true,
            &two.votes,
            vote(
                "auditor-3",
                PeriodReviewStatus::FindingRaised,
                Some("late invoice"),
            ),
        )
        .expect("a legal vote");
        assert_eq!(split.applied, None, "a split board reaches no outcome");
    }

    #[test]
    // covers: SC-07-25-10
    fn a_unanimity_site_applies_a_review_when_every_member_agrees() {
        let votes = [
            vote("auditor-1", PeriodReviewStatus::Reviewed, Some("first")),
            vote("auditor-2", PeriodReviewStatus::Reviewed, None),
        ];
        let plan = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            true,
            &votes,
            vote("auditor-3", PeriodReviewStatus::Reviewed, None),
        )
        .expect("a legal vote");
        assert_eq!(
            plan.applied,
            Some(AppliedBoardReview {
                status: PeriodReviewStatus::Reviewed,
                note: Some("first".to_string()),
            })
        );
    }

    #[test]
    // covers: SC-07-25-11
    fn a_member_changes_their_vote_and_a_finding_needs_its_own_majority() {
        let votes = [
            vote("auditor-1", PeriodReviewStatus::Reviewed, None),
            vote(
                "auditor-2",
                PeriodReviewStatus::FindingRaised,
                Some("missing receipt"),
            ),
        ];
        let changed = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &votes,
            vote(
                "auditor-3",
                PeriodReviewStatus::FindingRaised,
                Some("late invoice"),
            ),
        )
        .expect("a legal vote");
        assert_eq!(
            changed.applied,
            Some(AppliedBoardReview {
                status: PeriodReviewStatus::FindingRaised,
                note: Some("missing receipt".to_string()),
            })
        );
        assert_eq!(changed.votes.len(), 3);

        let second_round = plan_board_review(
            PeriodReviewStatus::Reviewed,
            3,
            false,
            &[],
            vote(
                "auditor-2",
                PeriodReviewStatus::FindingRaised,
                Some("late invoice"),
            ),
        )
        .expect("a legal vote");
        assert_eq!(
            second_round.applied, None,
            "one member cannot move a reviewed month"
        );
    }

    #[test]
    // covers: SC-07-25-09
    fn one_member_voting_twice_does_not_reach_a_majority_on_a_three_member_board() {
        let first = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &[],
            vote("auditor-1", PeriodReviewStatus::Reviewed, None),
        )
        .expect("a legal vote");
        let again = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &first.votes,
            vote("auditor-1", PeriodReviewStatus::Reviewed, None),
        )
        .expect("a legal vote");
        assert_eq!(again.applied, None);
        assert_eq!(
            again.votes.len(),
            1,
            "a repeated vote replaces, never doubles"
        );
    }

    #[test]
    // covers: SC-07-25-11
    fn a_member_changing_the_vote_replaces_the_earlier_target_and_note() {
        let first = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &[],
            vote("usr-1", PeriodReviewStatus::Reviewed, Some("looks fine")),
        )
        .expect("a legal vote");
        let changed = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &first.votes,
            vote("1", PeriodReviewStatus::FindingRaised, Some("late invoice")),
        )
        .expect("a legal vote");
        assert_eq!(changed.applied, None);
        assert_eq!(changed.votes.len(), 1, "a prefixed id is the same member");
        assert_eq!(changed.votes[0].target, PeriodReviewStatus::FindingRaised);
        assert_eq!(changed.votes[0].note.as_deref(), Some("late invoice"));
    }

    #[test]
    fn a_vote_for_a_status_the_month_cannot_move_to_is_refused() {
        let refused = plan_board_review(
            PeriodReviewStatus::AwaitingReview,
            3,
            false,
            &[],
            vote("auditor-1", PeriodReviewStatus::FindingResolved, None),
        );
        assert_eq!(refused, Err(TransitionError));
    }
}
