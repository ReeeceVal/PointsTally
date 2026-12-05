"""The phone settings preview page, phone-settings-preview:  py tools/settings_preview.py

Writes docs/phone-settings-preview.html from the glance app's settings.xml, strings and default
values, so the phone page can be read without a store build. It shows which settings appear, in
what order and with what limits; the real look is Garmin Connect's own.

    py tools/settings_preview.py          # write the page
    py tools/settings_preview.py --check  # exit 1 if the committed page is out of date

The repo checks run the same comparison. Stdlib only.
"""

import html
import os
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESOURCES = os.path.join(ROOT, "apps", "glance", "resources")
SETTINGS_XML = os.path.join(RESOURCES, "settings", "settings.xml")
PROPERTIES_XML = os.path.join(RESOURCES, "settings", "properties.xml")
STRINGS_XML = os.path.join(RESOURCES, "strings", "strings.xml")
PAGE_REL = "docs/phone-settings-preview.html"
PAGE = os.path.join(ROOT, *PAGE_REL.split("/"))
REGENERATE = "py tools/settings_preview.py"

STYLE = """\
:root { color-scheme: light; }
body { margin: 0; padding: 24px 16px; background: #eceef1; color: #1c1f24;
       font: 16px/1.4 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
main { max-width: 390px; margin: 0 auto; }
.note { margin: 0 0 16px; color: #5b626c; font-size: 13px; }
.phone { background: #fff; border-radius: 16px; overflow: hidden; }
h1 { margin: 0; padding: 16px; font-size: 18px; border-bottom: 1px solid #e3e6ea; }
h2 { margin: 0; padding: 16px 16px 2px; font-size: 14px; color: #5b626c; }
.description { margin: 0; padding: 0 16px 8px; color: #5b626c; font-size: 13px; }
.row { padding: 12px 16px; border-bottom: 1px solid #e3e6ea; }
.row:last-child { border-bottom: 0; }
.line { display: flex; align-items: center; justify-content: space-between; gap: 16px; }
.value { min-width: 56px; padding: 4px 8px; border: 1px solid #c3c8cf; border-radius: 6px;
         text-align: right; }
.switch { flex: none; width: 44px; height: 26px; border-radius: 13px; background: #c3c8cf;
          position: relative; }
.switch::after { content: ""; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px;
                 border-radius: 50%; background: #fff; }
.switch.on { background: #1f7a4d; }
.switch.on::after { left: 21px; }
.limits { margin: 4px 0 0; color: #5b626c; font-size: 13px; }
"""


def table(xml_text, tag):
    """{id: element} for the direct children called tag."""
    return {el.get("id"): el for el in ET.fromstring(xml_text).findall(tag)}


def resolve(reference, prefix, known, what):
    """The element a reference such as @Strings.Title names; a dangling one is an error."""
    key = (reference or "").removeprefix(prefix)
    if key not in known:
        raise ValueError(f"settings.xml names {what} {reference!r}, which doesn't exist")
    return known[key]


def text_of(reference, strings):
    return resolve(reference, "@Strings.", strings, "the string").text or ""


def limits_of(config, strings):
    """A number box's limits in words, with what the phone says when they're broken."""
    low, high = config.get("min"), config.get("max")
    if low is not None and high is not None:
        limits = f"Takes {html.escape(low)} to {html.escape(high)}."
    elif low is not None:
        limits = f"Takes {html.escape(low)} or more."
    elif high is not None:
        limits = f"Takes up to {html.escape(high)}."
    else:
        limits = ""
    if config.get("errorMessage"):
        limits += f' If not: "{html.escape(text_of(config.get("errorMessage"), strings))}"'
    return limits.strip()


def row(setting, properties, strings):
    if setting.tag != "setting":
        raise ValueError(f"settings.xml has a <{setting.tag}>; teach tools/settings_preview.py to draw it")
    title = html.escape(text_of(setting.get("title"), strings))
    prop = resolve(setting.get("propertyKey"), "@Properties.", properties, "the property")
    default = (prop.text or "").strip()
    config = setting.find("settingConfig")
    kind = None if config is None else config.get("type")
    note = ""
    if kind == "boolean":
        state, word = ("switch on", "On") if default == "true" else ("switch", "Off")
        control = f'<span class="{state}" role="img" aria-label="{word}"></span>'
    elif kind == "numeric":
        control = f'<span class="value">{html.escape(default)}</span>'
        limits = limits_of(config, strings)
        note = f'<p class="limits">{limits}</p>' if limits else ""
    elif kind == "password":
        # Masked, and the phone never shows the value back (api-heart-rate); empty by default.
        dots = "&bull;" * 6 if default else "&nbsp;"
        control = f'<span class="value" role="img" aria-label="Masked">{dots}</span>'
        note = '<p class="limits">Masked; optional</p>'
    else:
        raise ValueError(f"settings.xml has a {kind!r} setting; teach tools/settings_preview.py to draw it")
    return f'<div class="row"><div class="line"><span>{title}</span>{control}</div>{note}</div>\n'


def enabled_by(group, root, strings):
    """What turns the group on, in the words of the switch it names."""
    for setting in root.iter("setting"):
        if setting.get("propertyKey") == group.get("enableIfTrue"):
            title = html.escape(text_of(setting.get("title"), strings))
            return f'Off until "{title}" is on.'
    raise ValueError(f"settings.xml has no setting for enableIfTrue {group.get('enableIfTrue')!r}")


def render(settings_xml, strings_xml, properties_xml):
    """The whole page, from the three files' text."""
    strings = table(strings_xml, "string")
    properties = table(properties_xml, "property")
    body = ""
    root = ET.fromstring(settings_xml)
    for item in root:
        if item.tag == "group":
            body += f'<h2>{html.escape(text_of(item.get("title"), strings))}</h2>\n'
            if item.get("description"):
                body += f'<p class="description">{html.escape(text_of(item.get("description"), strings))}</p>\n'
            if item.get("enableIfTrue"):
                body += f'<p class="description">{enabled_by(item, root, strings)}</p>\n'
            for setting in item:
                body += row(setting, properties, strings)
        else:
            body += row(item, properties, strings)
    name = html.escape(text_of("@Strings.AppName", strings))
    return ("<!doctype html>\n"
            f"<!-- Generated by {REGENERATE}. Don't edit it; change the app's settings and rerun. -->\n"
            '<html lang="en">\n<head>\n<meta charset="utf-8">\n'
            '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
            f"<title>Phone Settings Preview</title>\n<style>\n{STYLE}</style>\n</head>\n<body>\n<main>\n"
            '<p class="note">Which settings the phone shows, in what order and with what limits, '
            "at their default values. The real page is drawn by Garmin Connect and looks different.</p>\n"
            f'<div class="phone">\n<h1>{name} settings</h1>\n{body}</div>\n</main>\n</body>\n</html>\n')


def read(path):
    with open(path, encoding="utf-8") as f:  # universal newlines, so a CRLF checkout compares equal
        return f.read()


def current():
    return render(read(SETTINGS_XML), read(STRINGS_XML), read(PROPERTIES_XML))


def stale():
    """What's wrong with the committed page, or None when it matches the app's settings."""
    try:
        wanted = current()
    except (OSError, ValueError, ET.ParseError) as e:
        return f"{PAGE_REL}: can't be generated: {e}"
    try:
        if read(PAGE) == wanted:
            return None
    except (OSError, UnicodeDecodeError):
        pass  # missing or unreadable: rewriting it fixes both
    return f"{PAGE_REL}: out of date with the glance app's settings; run {REGENERATE}"


def main(argv):
    if argv == ["--check"]:
        problem = stale()
        print(problem or f"{PAGE_REL} is up to date.")
        return 1 if problem else 0
    if argv:
        print(__doc__)
        return 2
    page = current()
    with open(PAGE, "w", encoding="utf-8", newline="\n") as f:
        f.write(page)
    print(f"Wrote {PAGE_REL}.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
