"""EPIC-11 / STORY-11-07: the manager pays an approved expense invoice from the finance desk."""
from __future__ import annotations

from decimal import Decimal

import pytest

from pages import ManagerCockpit
from support.professionals import activate, invite, manager_session
from support.flutter import by_id, by_id_prefix, text_of

D = Decimal
NET, VAT = D("1000.00"), D("200.00")


@pytest.mark.covers("SC-11-07-06")
@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_finance
def test_manager_pays_an_approved_expense_and_the_ledger_stays_balanced(login_as, page, api, actors, stack):
    manager = api.login(**actors["manager"])
    today = stack.fixture_today
    vendor = api.call("POST", "/api/v1/accounting/vendors", manager.token,
                      body={"name": "Temiz Hizmet A.S.", "tax_id": "0010180009"})
    expense = api.call("POST", "/api/v1/accounting/expenses", manager.token, body={
        "vendor_id": vendor["id"], "invoice_number": "FT-2026-001", "invoice_date": today,
        "category": "CLEANING", "net_amount": str(NET), "vat_amount": str(VAT),
    })
    # Four eyes: an invited auditor (who holds the expense approval permission) approves.
    approver_email, approver_password = "approver.auditor@e2e.test", "Approver-Pass-2026"
    owner = manager_session(api, actors["manager"]["email"], actors["manager"]["password"])
    invite(api, owner, approver_email, "AUDITOR")
    activate(api, stack, approver_email, approver_password)
    approver = api.login(approver_email, approver_password)
    api.call("POST", f"/api/v1/accounting/expenses/{expense['id']}/approve", approver.token)
    invoice_id = expense["id"]
    assert stack.sql(f"SELECT status FROM expense_invoices WHERE id = {invoice_id};") == "APPROVED"

    login_as("manager")
    ManagerCockpit(page).wait()
    by_id(page, "cockpit_finance_hub").click()
    row = by_id(page, f"expense_{invoice_id}")
    row.wait_for(timeout=20_000)
    assert "Onaylandı" in text_of(row)
    assert "1.200,00" in text_of(row)

    by_id(page, f"expense_pay_{invoice_id}").click()
    by_id(page, f"expense_pay_{invoice_id}").wait_for(state="detached", timeout=20_000)
    assert "Ödendi" in text_of(by_id(page, f"expense_{invoice_id}"))

    assert stack.sql(f"SELECT status FROM expense_invoices WHERE id = {invoice_id};") == "PAID"
    assert D(stack.sql(f"SELECT sum(amount) FROM expense_payments WHERE invoice_id = {invoice_id};")) == NET + VAT
    assert stack.sql(f"SELECT count(*) FROM expense_payments WHERE invoice_id = {invoice_id};") == "1"

    by_id(page, "finance_tab_ledger").click()
    by_id(page, "finance_account_report_pdf").wait_for(timeout=20_000)
    trial = api.call("GET", "/api/v1/accounting/trial-balance", manager.token)
    assert trial["balanced"] is True
    by_id_prefix(page, "trial_balance_").first.wait_for(timeout=15_000)
    assert by_id_prefix(page, "trial_balance_").count() == len(trial["rows"])
    assert by_id(page, "finance_section_error").count() == 0
