"""Tests for settings_preview.py, the phone settings preview:  py tools/test_settings_preview.py"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import settings_preview as p  # noqa: E402

STRINGS = """<strings>
    <string id="AppName">Tally &amp; Co</string>
    <string id="Goal">Weekly goal</string>
    <string id="Group">Birth date</string>
    <string id="GroupText">Used for your age.</string>
    <string id="Year">Year</string>
    <string id="YearError">Enter a year.</string>
    <string id="Alerts">Alerts</string>
    <string id="Own">Use my own</string>
</strings>"""
PROPERTIES = """<properties>
    <property id="goal" type="number">600</property>
    <property id="year" type="number">1990</property>
    <property id="alerts" type="boolean">true</property>
    <property id="own" type="boolean">false</property>
</properties>"""
SETTINGS = """<settings>
    <setting propertyKey="@Properties.goal" title="@Strings.Goal">
        <settingConfig type="numeric" min="50" max="2100" />
    </setting>
    <group id="g" title="@Strings.Group" description="@Strings.GroupText">
        <setting propertyKey="@Properties.year" title="@Strings.Year">
            <settingConfig type="numeric" min="1920" max="2030" errorMessage="@Strings.YearError" />
        </setting>
    </group>
    <setting propertyKey="@Properties.alerts" title="@Strings.Alerts">
        <settingConfig type="boolean" />
    </setting>
    <setting propertyKey="@Properties.own" title="@Strings.Own">
        <settingConfig type="boolean" />
    </setting>
</settings>"""


class Render(unittest.TestCase):

    def setUp(self):
        self.page = p.render(SETTINGS, STRINGS, PROPERTIES)

    def test_settings_come_in_the_file_order(self):
        places = [self.page.index(t) for t in ("Weekly goal", "Birth date", ">Year<", ">Alerts<", "Use my own")]
        self.assertEqual(places, sorted(places))

    def test_a_number_box_shows_its_default_range_and_error(self):
        self.assertIn('<span class="value">1990</span>', self.page)
        self.assertIn("Takes 1920 to 2030.", self.page)
        self.assertIn('If not: "Enter a year."', self.page)

    def test_a_group_names_the_switch_that_turns_it_on(self):
        tied = SETTINGS.replace('<group id="g"', '<group id="g" enableIfTrue="@Properties.own"')
        self.assertIn('Off until "Use my own" is on.', p.render(tied, STRINGS, PROPERTIES))
        self.assertNotIn("Off until", self.page)

    def test_a_group_tied_to_no_setting_is_refused(self):
        tied = SETTINGS.replace('<group id="g"', '<group id="g" enableIfTrue="@Properties.nope"')
        with self.assertRaises(ValueError):
            p.render(tied, STRINGS, PROPERTIES)

    def test_a_switch_shows_its_default(self):
        self.assertIn('<span class="switch on" role="img" aria-label="On">', self.page)
        self.assertIn('<span class="switch" role="img" aria-label="Off">', self.page)

    def test_a_group_shows_its_title_and_description(self):
        self.assertIn("<h2>Birth date</h2>", self.page)
        self.assertIn("Used for your age.", self.page)

    def test_text_is_escaped(self):
        self.assertIn("Tally &amp; Co settings", self.page)

    def test_a_password_box_is_masked(self):
        settings = SETTINGS.replace('<settingConfig type="boolean" />', '<settingConfig type="password" />', 1)
        page = p.render(settings, STRINGS, PROPERTIES)
        self.assertIn('aria-label="Masked"', page)
        self.assertNotIn(">true<", page)

    def test_the_page_has_no_scripts(self):
        self.assertNotIn("<script", self.page)

    def test_the_real_settings_can_be_drawn(self):
        self.assertIn("Weekly goal", p.current())

    def test_a_one_sided_range_still_shows(self):
        page = p.render(SETTINGS.replace(' max="2100"', ""), STRINGS, PROPERTIES)
        self.assertIn("Takes 50 or more.", page)
        page = p.render(SETTINGS.replace('min="50" ', ""), STRINGS, PROPERTIES)
        self.assertIn("Takes up to 2100.", page)

    def test_an_unknown_element_in_a_group_is_an_error(self):
        nested = SETTINGS.replace('description="@Strings.GroupText">', 'description="@Strings.GroupText"><note />')
        with self.assertRaisesRegex(ValueError, "<note>"):
            p.render(nested, STRINGS, PROPERTIES)

    def test_a_missing_string_is_an_error(self):
        with self.assertRaisesRegex(ValueError, "@Strings.Gone"):
            p.render(SETTINGS.replace("@Strings.Goal", "@Strings.Gone"), STRINGS, PROPERTIES)

    def test_a_missing_property_is_an_error(self):
        with self.assertRaisesRegex(ValueError, "@Properties.gone"):
            p.render(SETTINGS.replace("@Properties.goal", "@Properties.gone"), STRINGS, PROPERTIES)

    def test_a_setting_type_it_cannot_draw_is_an_error(self):
        with self.assertRaisesRegex(ValueError, "'list'"):
            p.render(SETTINGS.replace('type="boolean"', 'type="list"'), STRINGS, PROPERTIES)


class Stale(unittest.TestCase):

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.paths = {}
        for name, text in (("SETTINGS_XML", SETTINGS), ("STRINGS_XML", STRINGS),
                           ("PROPERTIES_XML", PROPERTIES)):
            path = os.path.join(folder.name, name)
            self.write(path, text)
            self.paths[name] = path
        self.paths["PAGE"] = os.path.join(folder.name, "page.html")
        patcher = mock.patch.multiple(p, **self.paths)
        patcher.start()
        self.addCleanup(patcher.stop)

    @staticmethod
    def write(path, text, newline="\n"):
        with open(path, "w", encoding="utf-8", newline=newline) as f:
            f.write(text)

    def test_a_page_matching_the_settings_passes(self):
        self.write(self.paths["PAGE"], p.current())
        self.assertIsNone(p.stale())

    def test_a_crlf_checkout_of_the_page_passes(self):
        self.write(self.paths["PAGE"], p.current(), newline="\r\n")
        self.assertIsNone(p.stale())

    def test_a_changed_setting_makes_the_page_stale(self):
        self.write(self.paths["PAGE"], p.current())
        self.write(self.paths["PROPERTIES_XML"], PROPERTIES.replace("600", "900"))
        self.assertIn("out of date", p.stale())

    def test_a_missing_page_is_stale(self):
        self.assertIn("out of date", p.stale())

    def test_a_page_that_is_not_utf8_is_stale(self):
        with open(self.paths["PAGE"], "wb") as f:
            f.write(b"\xff\xfe not utf-8")
        self.assertIn("out of date", p.stale())

    def test_settings_that_cannot_be_drawn_are_reported(self):
        self.write(self.paths["PAGE"], p.current())
        self.write(self.paths["SETTINGS_XML"], SETTINGS.replace("@Strings.Goal", "@Strings.Gone"))
        self.assertIn("can't be generated", p.stale())


if __name__ == "__main__":
    unittest.main()
