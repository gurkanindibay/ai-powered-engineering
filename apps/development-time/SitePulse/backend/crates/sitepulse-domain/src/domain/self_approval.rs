//! SM-5 four-eyes and sole-manager self-approval policy for corrections,
//! responsibility transfers, waivers/write-offs, and payment reassignments.

/// The actor's role class for four-eyes approval evaluation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FourEyesApprover {
    Manager,
    OtherAuthorized,
}

/// Site roster and authentication facts needed to evaluate a four-eyes decision.
#[derive(Debug, Clone, Copy)]
pub struct FourEyesApprovalContext {
    pub approver: FourEyesApprover,
    pub has_accountant: bool,
    pub active_managers: usize,
    pub is_requester: bool,
    pub approve: bool,
    pub stepped_up: bool,
}

/// Why a four-eyes decision is not allowed.
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum FourEyesApprovalError {
    #[error("The approver must be a different person from the requester (four-eyes)")]
    FourEyesRequired,
    #[error("Recent password verification is required for sole-manager self-approval")]
    StepUpRequired,
}

/// Authorizes a four-eyes decision and returns whether it is self-approved (SM-5).
///
/// # Errors
/// Rejects self-approval when the site has an accountant or more than one active
/// manager, when the caller is not a site manager, or when step-up authentication
/// is missing.
pub fn authorize_four_eyes_approval(
    context: FourEyesApprovalContext,
) -> Result<bool, FourEyesApprovalError> {
    if !context.is_requester || !context.approve {
        return Ok(false);
    }
    if context.approver != FourEyesApprover::Manager
        || context.active_managers != 1
        || context.has_accountant
    {
        return Err(FourEyesApprovalError::FourEyesRequired);
    }
    if !context.stepped_up {
        return Err(FourEyesApprovalError::StepUpRequired);
    }
    Ok(true)
}

/// Returns true when two audit actor strings (`user:<id> <email>`) identify the same person.
pub fn same_actor(a: &str, b: &str) -> bool {
    fn key(s: &str) -> &str {
        s.split_whitespace()
            .next()
            .map(|t| t.trim_start_matches("user:"))
            .unwrap_or_default()
    }
    let (ka, kb) = (key(a), key(b));
    !ka.is_empty() && (super::ids::same_id(ka, kb) || a.trim() == b.trim())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sole_manager_context() -> FourEyesApprovalContext {
        FourEyesApprovalContext {
            approver: FourEyesApprover::Manager,
            has_accountant: false,
            active_managers: 1,
            is_requester: true,
            approve: true,
            stepped_up: true,
        }
    }

    #[test]
    fn different_person_is_never_self_approved() {
        let mut ctx = sole_manager_context();
        ctx.is_requester = false;
        ctx.stepped_up = false;
        ctx.approver = FourEyesApprover::OtherAuthorized;
        assert_eq!(authorize_four_eyes_approval(ctx), Ok(false));
    }

    #[test]
    fn requester_rejection_does_not_require_step_up() {
        let mut ctx = sole_manager_context();
        ctx.approve = false;
        ctx.stepped_up = false;
        assert_eq!(authorize_four_eyes_approval(ctx), Ok(false));
    }

    #[test]
    fn sole_manager_without_accountant_self_approves_with_step_up() {
        let mut ctx = sole_manager_context();
        assert_eq!(authorize_four_eyes_approval(ctx), Ok(true));

        ctx.stepped_up = false;
        assert_eq!(
            authorize_four_eyes_approval(ctx),
            Err(FourEyesApprovalError::StepUpRequired)
        );
    }

    #[test]
    fn multiple_managers_or_accountant_blocks_self_approval() {
        let mut ctx = sole_manager_context();
        ctx.active_managers = 2;
        assert_eq!(
            authorize_four_eyes_approval(ctx),
            Err(FourEyesApprovalError::FourEyesRequired)
        );

        ctx.active_managers = 1;
        ctx.has_accountant = true;
        assert_eq!(
            authorize_four_eyes_approval(ctx),
            Err(FourEyesApprovalError::FourEyesRequired)
        );

        ctx.has_accountant = false;
        ctx.approver = FourEyesApprover::OtherAuthorized;
        assert_eq!(
            authorize_four_eyes_approval(ctx),
            Err(FourEyesApprovalError::FourEyesRequired)
        );
    }
}
