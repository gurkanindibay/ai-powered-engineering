-- Include the site address in site audit events without exposing addresses of other records.
CREATE OR REPLACE FUNCTION sp_audit_projection(value JSONB) RETURNS JSONB LANGUAGE sql IMMUTABLE AS $$
    SELECT COALESCE(jsonb_object_agg(key, CASE WHEN key = ANY(ARRAY['amount','principal_amount','delay_penalty','paid_principal','paid_penalty','allocated_advance','total_amount','total_budget','annual_amount','monthly_amount','rate_percent']) THEN to_jsonb(val #>> '{}') ELSE val END), '{}'::jsonb)
    || CASE WHEN value ? 'slug' AND value ? 'plan_type' AND value ? 'address'
       THEN jsonb_build_object('address', value->'address') ELSE '{}'::jsonb END
    FROM jsonb_each(value) AS fields(key, val)
    WHERE key = ANY(ARRAY['amount','principal_amount','delay_penalty','paid_principal','paid_penalty','allocated_advance','total_amount','total_budget','annual_amount','monthly_amount','rate_percent','status','role','is_active','must_change_password',
        'site_id','unit_id','owner_person_id','tenant_person_id','person_id',
        'debtor_type','payer_role','receipt_type','reverses_receipt_id',
        'settlement_status','matched_unit_id','auth_version','revoked_at',
        'approved_by','operator_user_id','expires_at','permissions','user_id','currency','auth_provider','budget_id','operating_budget_id','fiscal_year','year','allocation_basis',
        'preferred_channel','preferred_language'])
$$;
