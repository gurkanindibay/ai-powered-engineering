"""EPIC-12 resident screens driven through the real UI against the live backend.

Covers the person profile (edit, national id, merge), the contact preferences form, the
resident household member form and the embedded people directory (SC-12-04-03, SC-12-04-04).
Every action under test is a UI action; the API only arranges people, and each result is
asserted both on screen and in the database.
"""
from __future__ import annotations

import pytest

from pages import HouseholdMemberForm, ManagerCockpit, PeopleDirectory, ResidentHome
from support.flutter import by_id, by_id_prefix

VALID_TCKN = "10000000146"  # passes the TCKN checksum; the server stores only hash + mask


def _create_person_card(api, actors, full_name: str, email: str, phone: str) -> int:
    """Arrange a role-free person card through the API (not the action under test)."""
    session = api.login(actors["manager"]["email"], actors["manager"]["password"])
    api.call("POST", "/api/v1/site-admin/persons", session.token,
             body={"card": {"full_name": full_name, "phone": phone, "email": email}})
    return int(_persons_id(api.stack, email))


def _persons_id(stack, email: str) -> str:
    return stack.sql(f"SELECT id FROM persons WHERE lower(email) = lower('{email}') AND deleted_at IS NULL;")


def _person_row(stack, person_id: int) -> str:
    return stack.sql(
        "SELECT full_name || '|' || coalesce(phone, '') || '|' || coalesce(email, '') "
        f"FROM persons WHERE id = {person_id};"
    )


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-12-01")
@pytest.mark.covers("SC-12-04-03")
def test_manager_opens_embedded_people_tab_without_leaving_the_module(login_as, page, stack):
    login_as("manager")
    ManagerCockpit(page).wait()
    by_id(page, "btn_cockpit_manage_residents").click()
    by_id(page, "module_units_directory_btn").wait_for(timeout=15_000)

    with page.expect_response(
        lambda r: r.url.split("?", 1)[0].endswith("/api/v1/site-admin/persons") and r.request.method == "GET"
    ) as loaded:
        by_id(page, "module_people_directory_btn").click()
    assert loaded.value.status == 200

    by_id(page, "people_search_input").wait_for(timeout=15_000)
    # Embedded: the module's own sub-tabs and header action stay on screen, no pushed "Kişiler" page.
    assert by_id(page, "module_units_directory_btn").count() == 1
    assert by_id(page, "add_person_btn").count() == 1
    assert by_id(page, "add_resident_btn").count() == 0  # the header action follows the active tab
    expected = int(stack.sql("SELECT count(*) FROM persons WHERE deleted_at IS NULL AND merged_into_person_id IS NULL;"))
    assert expected > 0
    # The embedded directory renders data: at least one person row is on screen.
    by_id_prefix(page, "people_row_").first.wait_for(timeout=15_000)
    assert by_id_prefix(page, "people_row_").count() > 0
    assert by_id(page, "people_empty_state").count() == 0


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-12-01")
@pytest.mark.covers("SC-12-04-04")
def test_manager_creates_standalone_person_and_is_offered_a_next_step(login_as, page, stack):
    email = "yeni.kisi.e2e@example.test"
    before = int(stack.sql("SELECT count(*) FROM persons;"))
    login_as("manager")
    ManagerCockpit(page).wait()
    directory = PeopleDirectory(page).open()

    directory.start_create()
    with page.expect_response(
        lambda r: r.url.split("?", 1)[0].endswith("/api/v1/site-admin/persons") and r.request.method == "POST"
    ) as created:
        directory.save_person_form("Yeni Kisi E2E", phone="05320001122", email=email)
    assert created.value.status == 201

    # The offered next steps: assign to a unit or give a role.
    by_id(page, "person_next_assign_unit_btn").wait_for(timeout=15_000)
    assert by_id(page, "person_next_give_role_btn").count() == 1
    person_id = int(_persons_id(stack, email))
    assert int(stack.sql("SELECT count(*) FROM persons;")) == before + 1
    assert _person_row(stack, person_id).startswith("Yeni Kisi E2E|")
    assert stack.sql(
        f"SELECT count(*) FROM units WHERE owner_person_id = {person_id} OR tenant_person_id = {person_id};"
    ) == "0"  # a role-free card

    by_id(page, "person_next_dismiss_btn").click()
    by_id(page, "person_next_dismiss_btn").wait_for(state="detached", timeout=10_000)
    directory.search("Yeni Kisi E2E")
    directory.row(person_id).wait_for(timeout=15_000)
    assert by_id(page, f"person_unassigned_badge_{person_id}").count() == 1


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-12-01")
def test_manager_edits_person_national_id_and_preferences(login_as, page, stack, api, actors):
    person_id = _create_person_card(api, actors, "Profil Kisi E2E", "profil.e2e@example.test", "05320003344")
    login_as("manager")
    ManagerCockpit(page).wait()
    profile = PeopleDirectory(page).open().open_profile(person_id, "Profil Kisi E2E")

    # Edit name and contact.
    profile.edit("Profil Kisi Duzenlendi", phone="05320005566", email="profil.e2e@example.test")
    by_id(page, "person_national_id_btn").wait_for(timeout=15_000)
    assert _person_row(stack, person_id) == "Profil Kisi Duzenlendi|05320005566|profil.e2e@example.test"
    assert stack.wait_sql(
        f"SELECT full_name FROM persons WHERE id = {person_id};", "Profil Kisi Duzenlendi"
    ) == "Profil Kisi Duzenlendi"

    # National id: only the hash and a mask are stored.
    profile.set_national_id(VALID_TCKN, actors["manager"]["password"])
    masked = stack.wait_sql(f"SELECT coalesce(national_id_masked, '') FROM persons WHERE id = {person_id};",
                            "*******0146")
    assert masked == "*******0146"
    assert stack.sql(f"SELECT national_id_hash IS NOT NULL FROM persons WHERE id = {person_id};") == "t"
    assert stack.sql(f"SELECT coalesce(national_id, '') FROM persons WHERE id = {person_id};") == ""
    by_id(page, "person_national_id_clear_btn").wait_for(timeout=10_000)

    # Contact preferences: channel, language, emergency contact.
    profile.edit_preferences("WhatsApp", "English", "Acil Kisi E2E", "05320007788")
    assert stack.wait_sql(
        "SELECT preferred_channel || '|' || preferred_language || '|' || coalesce(emergency_contact_name, '') "
        f"|| '|' || coalesce(emergency_contact_phone, '') FROM persons WHERE id = {person_id};",
        "WHATSAPP|en|Acil Kisi E2E|05320007788",
    ) == "WHATSAPP|en|Acil Kisi E2E|05320007788"
    page.get_by_text("Acil durum: Acil Kisi E2E", exact=False).first.wait_for(timeout=10_000)


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-12-01")
def test_manager_edits_a_household_members_person_card(login_as, page, stack, api, actors):
    owner = api.login(actors["homeowner"]["email"], actors["homeowner"]["password"])
    unit_id = stack.sql("SELECT u.id FROM units u JOIN blocks b ON b.id = u.block_id "
                        "WHERE b.block_name = 'A Blok' AND u.unit_number = 14;")
    api.add_unit_member(owner, unit_id, "Hane Uyesi E2E", relationship="SPOUSE",
                        phone="05320009900", email="hane.e2e@example.test")
    member_id = int(_persons_id(stack, "hane.e2e@example.test"))
    login_as("manager")
    ManagerCockpit(page).wait()
    profile = PeopleDirectory(page).open().open_profile(member_id, "Hane Uyesi E2E")

    profile.edit("Hane Uyesi Duzenlendi", phone="05320009900", email="hane.e2e@example.test")
    by_id(page, "person_national_id_btn").wait_for(timeout=15_000)
    assert stack.wait_sql(f"SELECT full_name FROM persons WHERE id = {member_id};",
                          "Hane Uyesi Duzenlendi") == "Hane Uyesi Duzenlendi"
    # The household row follows the card (one person, referenced by the occupancy member).
    assert stack.sql(f"SELECT count(*) FROM occupancy_members WHERE person_id = {member_id};") == "1"


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-12-01")
def test_manager_merges_a_duplicate_person_card(login_as, page, stack, api, actors):
    source_id = _create_person_card(api, actors, "Kopya Kisi E2E", "kopya.e2e@example.test", "05320001111")
    target_id = _create_person_card(api, actors, "Asil Kisi E2E", "asil.e2e@example.test", "05320002222")
    login_as("manager")
    ManagerCockpit(page).wait()
    profile = PeopleDirectory(page).open().open_profile(source_id, "Kopya Kisi E2E")

    profile.merge_into(target_id, "Asil Kisi E2E", actors["manager"]["password"])

    assert stack.wait_sql(f"SELECT coalesce(merged_into_person_id::text, '') FROM persons WHERE id = {source_id};",
                          str(target_id)) == str(target_id)
    assert stack.sql(f"SELECT count(*) FROM persons WHERE id = {target_id} AND merged_into_person_id IS NULL;") == "1"
    # Back on the directory the merged card is gone and the surviving card stays.
    directory = PeopleDirectory(page)
    directory.search("Kisi E2E")
    directory.row(target_id).wait_for(timeout=15_000)
    assert directory.row(source_id).count() == 0


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.gui_id("GUI-12-01")
def test_home_owner_adds_a_household_member_from_the_resident_home(login_as, page, stack):
    members_sql = ("SELECT count(*) FROM occupancy_members m JOIN persons p ON p.id = m.person_id "
                   "WHERE p.full_name = 'Hane Uyesi Yeni E2E';")
    assert stack.sql(members_sql) == "0"
    login_as("homeowner")
    ResidentHome(page).wait()

    form = HouseholdMemberForm(page).open()
    form.save("Hane Uyesi Yeni E2E", "Çocuğu", phone="05320004455", email="hane.yeni.e2e@example.test")

    assert stack.wait_sql(members_sql, "1") == "1"
    assert stack.sql(
        "SELECT m.relationship || '|' || coalesce(p.phone, '') || '|' || coalesce(p.email, '') "
        "FROM occupancy_members m JOIN persons p ON p.id = m.person_id "
        "WHERE p.full_name = 'Hane Uyesi Yeni E2E';"
    ) == "CHILD|05320004455|hane.yeni.e2e@example.test"
    page.get_by_text("Hane Uyesi Yeni E2E", exact=False).first.wait_for(timeout=15_000)
