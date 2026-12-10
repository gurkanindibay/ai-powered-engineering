//! Re-checks, inside the payment transaction, that the liabilities the payer
//! designated can still be collected.

use super::{PaymentError, PaymentResult};
use crate::models::PaymentDesignation;

pub(super) async fn ensure_collectable_in_transaction(
    tx: &deadpool_postgres::Transaction<'_>,
    unit_num: i64,
    des: &PaymentDesignation,
) -> PaymentResult<()> {
    let db_err = |e: Box<dyn std::error::Error + Send + Sync>| {
        PaymentError::Unavailable(format!(
            "Payment was not recorded: {}",
            crate::db::describe_db_error(e.as_ref())
        ))
    };
    for due_id_str in &des.due_ids {
        if let Ok(id_num) = crate::db::require_id("dues liability", due_id_str) {
            if let Some(status) =
                crate::db::payment_ops_repository::tx_due_status_by_id(tx, id_num, unit_num)
                    .await
                    .map_err(|e| db_err(Box::new(e)))?
            {
                if status == "PAID" {
                    return Err(PaymentError::Conflict(
                        "The designated liability is already PAID".to_string(),
                    ));
                } else if status == "CANCELLED" {
                    return Err(PaymentError::Conflict(
                        "The designated liability is CANCELLED".to_string(),
                    ));
                }
            }
        }
    }
    for period in &des.periods {
        let statuses =
            crate::db::payment_ops_repository::tx_due_statuses_by_period(tx, unit_num, period)
                .await
                .map_err(|e| db_err(Box::new(e)))?;
        if !statuses.is_empty() {
            if statuses.iter().all(|s| s == "PAID") {
                return Err(PaymentError::Conflict(
                    "The designated liability is already PAID".to_string(),
                ));
            } else if statuses.iter().all(|s| s == "CANCELLED") {
                return Err(PaymentError::Conflict(
                    "The designated liability is CANCELLED".to_string(),
                ));
            }
        }
    }
    Ok(())
}
