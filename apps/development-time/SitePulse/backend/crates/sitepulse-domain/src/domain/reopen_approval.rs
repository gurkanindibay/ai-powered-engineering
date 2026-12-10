//! Authorization rules for approving a billing period reopen (T5, SM-5).

/// The actor's authority at the site, independent of authentication details.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReopenApprover {
    Auditor,
    Manager,
    Other,
}

/// Site roster and authentication facts needed to evaluate an approval.
#[derive(Debug, Clone, Copy)]
pub struct ReopenApprovalContext {
    pub approver: ReopenApprover,
    pub has_auditor: bool,
    pub has_accountant: bool,
    pub active_managers: usize,
    pub is_requester: bool,
    pub stepped_up: bool,
}

/// Why an approval is not allowed.
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum ReopenApprovalError {
    #[error("Only the site auditor may approve this reopen")]
    AuditorRequired,
    #[error("The requester cannot approve this reopen")]
    FourEyesRequired,
    #[error("Only a site manager may approve this reopen")]
    ManagerRequired,
    #[error("Recent password verification is required")]
    StepUpRequired,
}

/// Authorizes an approval and returns whether it is self-approved.
///
/// # Errors
/// Rejects actors or authentication states that do not satisfy T5 and SM-5.
pub fn authorize_reopen_approval(
    context: ReopenApprovalContext,
) -> Result<bool, ReopenApprovalError> {
    if context.has_auditor {
        if context.approver != ReopenApprover::Auditor {
            return Err(ReopenApprovalError::AuditorRequired);
        }
        if context.is_requester {
            return Err(ReopenApprovalError::FourEyesRequired);
        }
        return Ok(false);
    }
    if context.approver != ReopenApprover::Manager {
        return Err(ReopenApprovalError::ManagerRequired);
    }
    if context.is_requester && (context.active_managers != 1 || context.has_accountant) {
        return Err(ReopenApprovalError::FourEyesRequired);
    }
    if !context.stepped_up {
        return Err(ReopenApprovalError::StepUpRequired);
    }
    Ok(context.is_requester)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn manager() -> ReopenApprovalContext {
        ReopenApprovalContext {
            approver: ReopenApprover::Manager,
            has_auditor: false,
            has_accountant: false,
            active_managers: 1,
            is_requester: true,
            stepped_up: true,
        }
    }

    #[test]
    fn auditor_is_the_only_approver_when_present() {
        let mut context = manager();
        context.has_auditor = true;
        assert_eq!(
            authorize_reopen_approval(context),
            Err(ReopenApprovalError::AuditorRequired)
        );
        context.approver = ReopenApprover::Auditor;
        assert_eq!(
            authorize_reopen_approval(context),
            Err(ReopenApprovalError::FourEyesRequired)
        );
        context.is_requester = false;
        context.stepped_up = false;
        assert_eq!(authorize_reopen_approval(context), Ok(false));
    }

    #[test]
    fn manager_fallback_requires_step_up_and_respects_four_eyes() {
        let mut context = manager();
        assert_eq!(authorize_reopen_approval(context), Ok(true));
        context.stepped_up = false;
        assert_eq!(
            authorize_reopen_approval(context),
            Err(ReopenApprovalError::StepUpRequired)
        );
        context.stepped_up = true;
        context.has_accountant = true;
        assert_eq!(
            authorize_reopen_approval(context),
            Err(ReopenApprovalError::FourEyesRequired)
        );
        context.has_accountant = false;
        context.active_managers = 2;
        assert_eq!(
            authorize_reopen_approval(context),
            Err(ReopenApprovalError::FourEyesRequired)
        );
        context.is_requester = false;
        assert_eq!(authorize_reopen_approval(context), Ok(false));
        context.approver = ReopenApprover::Other;
        assert_eq!(
            authorize_reopen_approval(context),
            Err(ReopenApprovalError::ManagerRequired)
        );
    }
}
