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
}
