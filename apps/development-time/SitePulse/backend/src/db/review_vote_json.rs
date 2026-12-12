//! JSON form of the open monthly audit board round stored on
//! `dues_periods.review_votes` and on the applied `DUES_PERIOD_REVIEWED` event (RL-5).

use sitepulse_domain::domain::{PeriodBoardVote, PeriodReviewStatus};

/// The JSON array a monthly review round is stored as.
pub(crate) fn round_votes_json(round: &[PeriodBoardVote]) -> serde_json::Value {
    serde_json::Value::Array(
        round
            .iter()
            .map(|vote| {
                serde_json::json!({
                    "user_id": vote.user_id,
                    "target_status": vote.target.as_str(),
                    "note": vote.note,
                })
            })
            .collect(),
    )
}

/// Reads a stored round; unknown entries are skipped.
pub(crate) fn round_votes(json: &serde_json::Value) -> Vec<PeriodBoardVote> {
    json.as_array()
        .map(|votes| {
            votes
                .iter()
                .filter_map(|vote| {
                    let user_id = vote.get("user_id")?.as_str()?;
                    let target = vote
                        .get("target_status")
                        .and_then(|value| value.as_str())
                        .and_then(PeriodReviewStatus::parse)?;
                    Some(PeriodBoardVote {
                        user_id: user_id.to_string(),
                        target,
                        note: vote
                            .get("note")
                            .and_then(|value| value.as_str())
                            .map(ToString::to_string),
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}
