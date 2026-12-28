//! Floor assignment rules for bulk unit creation in a residential block.
//!
//! Distributes units across the block's configured floor count instead of
//! assuming a fixed number of units per floor.

/// Assigns a 1-based floor number to the unit at `index` (0-based) within a
/// batch of `unit_count` units across `total_floors` floors.
///
/// When `unit_count` is a multiple of `total_floors`, every floor gets the
/// exact same number of units (`unit_count / total_floors`). Otherwise, the
/// remainder is spread across the lowest floors (`base + 1` on the first
/// `unit_count % total_floors` floors, `base` on the rest).
pub fn assign_batch_unit_floor(index: usize, unit_count: usize, total_floors: i32) -> i32 {
    let floors = total_floors.max(1) as usize;
    let count = unit_count.max(1);
    let idx = index.min(count - 1);
    let base = count / floors;
    let remainder = count % floors;
    let cutoff = remainder * (base + 1);
    if idx < cutoff {
        (idx / (base + 1) + 1) as i32
    } else {
        (remainder + (idx - cutoff) / base + 1) as i32
    }
}

#[cfg(test)]
mod tests {
    use super::assign_batch_unit_floor;

    fn floors_for(unit_count: usize, total_floors: i32) -> Vec<i32> {
        (0..unit_count)
            .map(|i| assign_batch_unit_floor(i, unit_count, total_floors))
            .collect()
    }

    #[test]
    fn even_distribution_matches_floor_count() {
        assert_eq!(floors_for(6, 3), vec![1, 1, 2, 2, 3, 3]);
        assert_eq!(floors_for(4, 2), vec![1, 1, 2, 2]);
        assert_eq!(floors_for(12, 4), vec![1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4]);
    }

    #[test]
    fn remainder_is_spread_across_lower_floors() {
        assert_eq!(floors_for(7, 3), vec![1, 1, 1, 2, 2, 3, 3]);
        assert_eq!(floors_for(5, 3), vec![1, 1, 2, 2, 3]);
        assert_eq!(floors_for(5, 4), vec![1, 1, 2, 3, 4]);
    }

    #[test]
    fn fewer_units_than_floors_places_one_per_floor() {
        assert_eq!(floors_for(2, 5), vec![1, 2]);
        assert_eq!(floors_for(1, 3), vec![1]);
    }

    #[test]
    fn non_positive_floor_count_clamps_to_single_floor() {
        assert_eq!(floors_for(3, 0), vec![1, 1, 1]);
        assert_eq!(floors_for(3, -2), vec![1, 1, 1]);
    }
}
