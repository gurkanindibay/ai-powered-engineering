"""Shared person picker and the owners & residents unit workspace (REQ-042).

Action, unit and registration pages have no name/phone/email inputs: a person is chosen
or created through `SpPersonField` -> `showSpPersonPicker` -> `SpPersonForm`.
"""
from __future__ import annotations

import re

from playwright.sync_api import Locator, Page
from playwright.sync_api import TimeoutError as PlaywrightTimeoutError

from support.flutter import (
    by_id,
    by_id_prefix,
    directory_has_more_pages,
    fill,
    turn_directory_page,
    wait_for_frames,
)


class PersonPicker:
    """Chooses or creates the person card of one `SpPersonField` (its id is `field_id`)."""

    def __init__(self, page: Page, field_id: str):
        self.page = page
        self.field_id = field_id

    def _open(self) -> None:
        by_id(self.page, self.field_id).click()
        by_id(self.page, "sp_person_search").wait_for(timeout=10_000)

    def _chosen(self) -> None:
        by_id(self.page, f"{self.field_id}_card").wait_for(timeout=15_000)

    def create(self, full_name: str, phone: str = "", email: str = "", reuse_existing: bool = False) -> None:
        """Create a new card from the picker and choose it.

        With `reuse_existing`, a card the duplicate check offers for the typed data is chosen
        instead when there is one (the form refuses a second card with the same e-mail).
        """
        self._open()
        by_id(self.page, "sp_person_create").click()
        by_id(self.page, "person_form_name").wait_for(timeout=10_000)
        fill(self.page, "person_form_name", full_name)
        if phone:
            fill(self.page, "person_form_phone", phone)
        if email:
            fill(self.page, "person_form_email", email)
        if email or phone:
            checking = by_id(self.page, "person_form_checking")
            candidate_any = by_id_prefix(self.page, "person_form_use_").first
            try:
                checking.or_(candidate_any).first.wait_for(timeout=1_500)
            except PlaywrightTimeoutError:
                pass
            checking.wait_for(state="detached", timeout=15_000)
        candidate = by_id_prefix(self.page, "person_form_use_").first
        if reuse_existing and candidate.count() > 0:
            candidate.click()
        else:
            by_id(self.page, "person_form_save").click()
        self._chosen()

    def choose(self, person_id: int | str, query: str) -> None:
        """Search for an existing card and choose it."""
        self._open()
        fill(self.page, "sp_person_search", query)
        result = by_id(self.page, f"sp_person_result_{person_id}")
        result.wait_for(timeout=10_000)
        result.click()
        self._chosen()


class UnitWorkspace:
    """The module's unit workspace, opened from a unit row on the residents tab."""

    def __init__(self, page: Page):
        self.page = page

    def open(self, unit_id: str) -> "UnitWorkspace":
        prefix = "module_unit_actions_"
        btn = by_id(self.page, f"{prefix}{unit_id}")
        while btn.count() == 0 and directory_has_more_pages(self.page):
            turn_directory_page(self.page, prefix, direction="next")
        btn.scroll_into_view_if_needed()
        btn.click()
        by_id(self.page, "workspace_actions").wait_for(timeout=10_000)
        return self

    def action(self, unit_id: str, *names: str) -> str:
        """Tap the first of `names` the workspace offers for the unit; return its name.

        The action list builds rows lazily, so it is scrolled until a row exists.
        """
        rows = {name: by_id(self.page, f"workspace_action_{name}_{unit_id}") for name in names}
        self.page.mouse.move(640, 500)
        for _ in range(12):
            for name, row in rows.items():
                if row.count() > 0:
                    row.click()
                    return name
            self.page.mouse.wheel(0, 400)
            wait_for_frames(self.page)
        raise AssertionError(f"unit {unit_id}: none of the workspace actions {names} is offered")

    def _scroll_into_view(self, locator: Locator) -> None:
        """Scroll Flutter's canvas view until `locator` is inside the viewport."""
        viewport = self.page.viewport_size or self.page.evaluate(
            "() => ({width: window.innerWidth, height: window.innerHeight})"
        )
        self.page.mouse.move(viewport["width"] / 2, viewport["height"] / 2)
        box = None
        for _ in range(12):
            box = locator.bounding_box()
            if box is None:
                return
            if box["y"] >= 0 and box["y"] + box["height"] <= viewport["height"]:
                return
            delta = -400 if box["y"] < 0 else 400
            self.page.mouse.wheel(0, delta)
            wait_for_frames(self.page)
        raise AssertionError(
            f"{locator} remained outside viewport {viewport} after 12 wheel steps "
            f"(last bounding_box={box})"
        )

    def back(self) -> None:
        """Return from the workspace to the directory it was opened from."""
        button = by_id(self.page, "workspace_return_btn")
        try:
            # The button can lag behind a just-closed overlay (statement, dialog).
            button.wait_for(state="visible", timeout=5_000)
        except PlaywrightTimeoutError:
            return
        self._scroll_into_view(button)
        button.click()
        button.wait_for(state="detached", timeout=10_000)

    def close(self) -> None:
        """Leave the workspace and the module page, back to the residents tab."""
        self.back()
        module = by_id(self.page, "module_bottom_close_btn")
        if module.count() > 0:
            self._scroll_into_view(module)
            module.click()
            module.wait_for(state="detached", timeout=10_000)


def choose_menu_item(page: Page, label: str) -> None:
    """Pick an entry of the open Flutter dropdown menu (exposed as role=menuitem)."""
    option = page.get_by_role("menuitem", name=re.compile(rf"^{re.escape(label)}$")).last
    option.wait_for(timeout=5_000)
    option.click()
    option.wait_for(state="detached", timeout=5_000)


class PeopleDirectory:
    """'Kişiler' sub-tab of the owners & residents module, and the person screens opened from it."""

    def __init__(self, page: Page):
        self.page = page

    def open(self) -> "PeopleDirectory":
        """Cockpit -> Sakinler & Malikler -> Kişiler sub-tab (the embedded directory)."""
        by_id(self.page, "btn_cockpit_manage_residents").click()
        by_id(self.page, "module_people_directory_btn").click()
        by_id(self.page, "people_search_input").wait_for(timeout=15_000)
        return self

    def search(self, query: str) -> None:
        fill(self.page, "people_search_input", query)

    def row(self, person_id: int | str) -> Locator:
        return by_id(self.page, f"people_row_{person_id}")

    def open_profile(self, person_id: int | str, query: str) -> "PersonProfileScreen":
        self.search(query)
        row = self.row(person_id)
        row.wait_for(timeout=15_000)
        row.click()
        return PersonProfileScreen(self.page).wait()

    def start_create(self) -> None:
        """Tap 'Yeni Kişi Ekle' and wait for the person form."""
        by_id(self.page, "add_person_btn").click()
        by_id(self.page, "person_form_name").wait_for(timeout=10_000)

    def save_person_form(self, full_name: str, phone: str = "", email: str = "") -> None:
        """Fill and submit the person form (create or edit), waiting out the duplicate check."""
        fill(self.page, "person_form_name", full_name)
        if phone:
            fill(self.page, "person_form_phone", phone)
        if email:
            fill(self.page, "person_form_email", email)
        checking = by_id(self.page, "person_form_checking")
        try:
            checking.wait_for(timeout=1_500)
        except PlaywrightTimeoutError:
            pass
        checking.wait_for(state="detached", timeout=15_000)
        by_id(self.page, "person_form_save").click()


class PersonProfileScreen:
    """A person's profile page (identity, contact, preferences, merge)."""

    def __init__(self, page: Page):
        self.page = page

    def wait(self) -> "PersonProfileScreen":
        by_id(self.page, "person_edit_btn").wait_for(timeout=15_000)
        return self

    def _scroll_to(self, test_id: str) -> Locator:
        target = by_id(self.page, test_id)
        target.wait_for(timeout=10_000)
        target.scroll_into_view_if_needed()
        return target

    def edit(self, full_name: str, phone: str = "", email: str = "") -> None:
        by_id(self.page, "person_edit_btn").click()
        by_id(self.page, "person_form_name").wait_for(timeout=10_000)
        PeopleDirectory(self.page).save_person_form(full_name, phone, email)
        by_id(self.page, "person_form_save").wait_for(state="detached", timeout=15_000)

    def set_national_id(self, value: str, password: str) -> None:
        from pages.shell import Shell

        self._scroll_to("person_national_id_btn").click()
        fill(self.page, "field_sp_prompt", value)
        by_id(self.page, "btn_sp_prompt_submit").click()
        Shell(self.page).confirm_step_up(password)
        by_id(self.page, "btn_sp_prompt_submit").wait_for(state="detached", timeout=15_000)

    def edit_preferences(self, channel: str, language: str, emergency_name: str, emergency_phone: str) -> None:
        self._scroll_to("person_preferences_btn").click()
        by_id(self.page, "person_pref_channel").wait_for(timeout=10_000)
        by_id(self.page, "person_pref_channel").click()
        choose_menu_item(self.page, channel)
        by_id(self.page, "person_pref_language").click()
        choose_menu_item(self.page, language)
        fill(self.page, "person_pref_emergency_name", emergency_name)
        fill(self.page, "person_pref_emergency_phone", emergency_phone)
        by_id(self.page, "person_pref_save_btn").click()
        by_id(self.page, "person_pref_save_btn").wait_for(state="detached", timeout=15_000)

    def merge_into(self, target_id: int | str, target_query: str, password: str) -> None:
        from pages.shell import Shell

        self._scroll_to("person_merge_btn").click()
        by_id(self.page, "sp_person_search").wait_for(timeout=10_000)
        fill(self.page, "sp_person_search", target_query)
        result = by_id(self.page, f"sp_person_result_{target_id}")
        result.wait_for(timeout=10_000)
        result.click()
        by_id(self.page, "person_merge_confirm_btn").click()
        Shell(self.page).confirm_step_up(password)
        by_id(self.page, "person_merge_btn").wait_for(state="detached", timeout=15_000)


class HouseholdMemberForm:
    """Resident self-service 'Yeni Hane Sakini Ekle' page, opened from the household card."""

    def __init__(self, page: Page):
        self.page = page

    def open(self) -> "HouseholdMemberForm":
        add = by_id(self.page, "btn_manual_add_resident")
        add.wait_for(timeout=20_000)
        add.scroll_into_view_if_needed()
        add.click()
        by_id(self.page, "household_name_field").wait_for(timeout=10_000)
        return self

    def save(self, full_name: str, relationship_label: str, phone: str = "", email: str = "") -> None:
        fill(self.page, "household_name_field", full_name)
        by_id(self.page, "household_relationship_field").click()
        choose_menu_item(self.page, relationship_label)
        if phone:
            fill(self.page, "household_phone_field", phone)
        if email:
            fill(self.page, "household_email_field", email)
        by_id(self.page, "household_save_button").click()
        by_id(self.page, "household_save_button").wait_for(state="detached", timeout=15_000)
