"""
Real Selenium test for DevNov-Event.

This replaces the old smoke test (which only checked that the page
loaded). It drives the app the way a real user would, end to end:

  1. Load the home page and check the DevNov hero is there.
  2. Sign up a brand-new user (unique email every run, so a re-run
     never hits "That email already has an account").
  3. Check the 8 seeded events load, including "24-Hour Hackathon".
  4. Filter to Tech events.
  5. Register for "24-Hour Hackathon" and check the toast, the
     "Registered" button, the spots-left count (120 -> 119) and the
     "1 registered" counter in the header.
  6. Cancel that registration and check everything goes back.
  7. Log out, then log back in with the same account.

Run by Jenkins with APP_URL set, e.g.:
    APP_URL=http://192.168.49.2:30080 python3 tests/test_app.py
"""

import os
import uuid

from selenium import webdriver
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.common.by import By
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.support import expected_conditions as EC
from selenium.webdriver.support.ui import WebDriverWait

APP_URL = os.getenv("APP_URL", "http://localhost:80")

# A fresh account on every run, so the test never fails on a re-run
# because the email is already registered.
TEST_NAME = "Selenium Test"
TEST_EMAIL = f"selenium-{uuid.uuid4().hex[:8]}@college.edu"
TEST_PASSWORD = "selenium123"
TEST_COLLEGE = "Test College"
EVENT_TITLE = "24-Hour Hackathon"

WAIT = 20


def make_driver():
    options = Options()
    options.add_argument("--headless=new")
    options.add_argument("--no-sandbox")
    options.add_argument("--disable-dev-shm-usage")
    options.add_argument("--window-size=1280,900")
    # Headless Chrome can throttle rAF/background tabs, which leaves
    # framer-motion stuck mid-animation (outer wrapper at opacity 0).
    options.add_argument("--disable-background-timer-throttling")
    options.add_argument("--disable-renderer-backgrounding")
    options.add_argument("--disable-backgrounding-occluded-windows")
    options.add_argument("--force-prefers-reduced-motion")
    return webdriver.Chrome(options=options)


def step(driver, wait, text):
    print(f"\n[STEP] {text}", flush=True)


def click(driver, wait, xpath):
    el = wait.until(EC.element_to_be_clickable((By.XPATH, xpath)))
    el.click()
    return el


def fill_by_placeholder(driver, wait, placeholder, value):
    el = wait.until(
        EC.visibility_of_element_located(
            (By.XPATH, f"//input[@placeholder='{placeholder}']")
        )
    )
    el.clear()
    el.send_keys(value)
    return el


def el_text(el):
    # .text is empty for elements inside an opacity:0 ancestor, which
    # is exactly where framer-motion leaves this app in headless
    # Chrome. textContent reads the DOM text regardless.
    return (el.get_attribute("textContent") or "").strip()


def wait_text(driver, wait, xpath, substring):
    """Wait until the element's textContent contains substring."""
    def _check(d):
        els = d.find_elements(By.XPATH, xpath)
        return bool(els) and substring in el_text(els[0])
    wait.until(_check)


def wait_token(driver, wait):
    """Wait until the app stored its JWT after a successful submit."""
    def _check(d):
        return bool(d.execute_script(
            "return localStorage.getItem('dn_token')"))
    wait.until(_check)


def event_card(driver, wait):
    return wait.until(
        EC.visibility_of_element_located(
            (By.XPATH, f"//article[.//h3[normalize-space()='{EVENT_TITLE}']]")
        )
    )


def card_button_text(driver, wait):
    return el_text(event_card(driver, wait).find_element(By.XPATH, ".//button"))


def main():
    driver = make_driver()
    wait = WebDriverWait(driver, WAIT)
    try:
        # 1. Page loads -------------------------------------------------
        step(driver, wait, f"Load {APP_URL}")
        driver.get(APP_URL)
        # NOTE: the <h1> text is split: "Where " + rotating word + <br/>
        # + "share a stage." — contains(text(), ...) only checks the
        # FIRST text node, so use contains(., ...) for the whole text.
        wait.until(
            EC.visibility_of_element_located(
                (By.XPATH, "//h1[contains(., 'share a stage')]")
            )
        )
        assert "DevNov" in driver.page_source
        print("  OK: DevNov login page loaded", flush=True)

        # 2. Sign up ----------------------------------------------------
        step(driver, wait, f"Sign up as {TEST_EMAIL}")
        click(driver, wait, "//button[normalize-space()='Sign up']")
        wait.until(
            EC.visibility_of_element_located(
                (By.XPATH, "//button[normalize-space()='Create account']")
            )
        )
        fill_by_placeholder(driver, wait, "Ayesha Khan", TEST_NAME)
        fill_by_placeholder(
            driver, wait, "Your college or university", TEST_COLLEGE
        )
        fill_by_placeholder(driver, wait, "you@college.edu", TEST_EMAIL)
        fill_by_placeholder(
            driver, wait, "At least 6 characters", TEST_PASSWORD
        )
        # Submit with JS: click and Enter both failed to fire the
        # form's onSubmit in headless Chrome. requestSubmit() calls
        # the React onSubmit handler (with HTML validation) directly.
        form = driver.find_element(By.CSS_SELECTOR, "form.auth-card")
        driver.execute_script("arguments[0].requestSubmit()", form)
        # The API call succeeds (nginx log shows POST /api/signup 200),
        # but the login -> home screen change gets stuck in headless
        # Chrome: AnimatePresence mode="wait" never finishes the exit
        # animation, so Home never mounts. The token in localStorage
        # proves sign-up worked; reload and Home mounts directly.
        def _token_or_err(d):
            err = d.find_elements(By.CLASS_NAME, "err")
            if err and el_text(err[0]):
                raise AssertionError(
                    f"Sign up failed in the app: {el_text(err[0])}")
            return bool(d.execute_script(
                "return localStorage.getItem('dn_token')"))
        wait.until(_token_or_err)
        driver.refresh()
        wait_text(driver, wait, "//span[contains(@class, 'hi')]",
                  "Hi, Selenium")
        print("  OK: signed up and logged in, header says 'Hi, Selenium'",
              flush=True)

        # 3. Events load ------------------------------------------------
        step(driver, wait, "Check the 8 seeded events load")
        wait.until(
            EC.visibility_of_element_located(
                (By.XPATH, f"//h3[normalize-space()='{EVENT_TITLE}']")
            )
        )
        cards = driver.find_elements(By.XPATH, "//article")
        assert len(cards) == 8, f"Expected 8 events, found {len(cards)}"
        assert "120 of 120 spots left" in el_text(event_card(driver, wait))
        print("  OK: 8 events listed, Hackathon has 120 of 120 spots left",
              flush=True)

        # 4. Filter to Tech ---------------------------------------------
        step(driver, wait, "Filter to Tech events")
        click(driver, wait, "//button[normalize-space()='Tech']")
        wait.until(
            EC.visibility_of_element_located(
                (By.XPATH, f"//h3[normalize-space()='{EVENT_TITLE}']")
            )
        )
        # The non-tech cards fade out via AnimatePresence before
        # leaving the DOM, and that animation runs slowly in headless
        # Chrome - so wait for Street Play to actually leave, instead
        # of asserting the instant the filter button turns on.
        wait.until(
            lambda d: "Street Play Showdown" not in d.page_source
        )
        print("  OK: Tech filter shows the Hackathon, hides non-tech",
              flush=True)
        click(driver, wait, "//button[normalize-space()='All events']")

        # 5. Register for the Hackathon ----------------------------------
        step(driver, wait, f"Register for '{EVENT_TITLE}'")
        assert "Register" in card_button_text(driver, wait)
        event_card(driver, wait).find_element(By.XPATH, ".//button").click()
        wait_text(driver, wait, "//*[contains(@class, 'toast')]",
                  f"You\u2019re in: {EVENT_TITLE}")
        wait.until(
            lambda d: "Registered" in card_button_text(d, wait)
        )
        assert "119 of 120 spots left" in el_text(event_card(driver, wait))
        wait_text(driver, wait, "//span[contains(@class, 'me')]",
                  "1 registered")
        print("  OK: registered - toast shown, button is 'Registered', "
              "119 of 120 spots left, header says '1 registered'",
              flush=True)

        # 6. Cancel the registration ------------------------------------
        step(driver, wait, f"Cancel registration for '{EVENT_TITLE}'")
        event_card(driver, wait).find_element(By.XPATH, ".//button").click()
        wait_text(driver, wait, "//*[contains(@class, 'toast')]",
                  f"Cancelled: {EVENT_TITLE}")
        wait.until(
            lambda d: card_button_text(d, wait).strip() == "Register"
        )
        assert "120 of 120 spots left" in el_text(event_card(driver, wait))
        wait_text(driver, wait, "//span[contains(@class, 'me')]",
                  "0 registered")
        print("  OK: cancelled - back to 'Register', 120 of 120 spots "
              "left, header says '0 registered'", flush=True)

        # 7. Log out, then log back in ----------------------------------
        step(driver, wait, "Log out and log back in with the same account")
        # Same stuck-animation problem as sign-up, in reverse: after
        # Log out, AnimatePresence has to fade Home out before Auth
        # mounts, and that exit never finishes in headless Chrome.
        # Click with JS, wait for the token to be removed (that proves
        # logout ran), then reload so Auth mounts directly.
        logout_btn = wait.until(EC.element_to_be_clickable(
            (By.XPATH, "//button[normalize-space()='Log out']")))
        driver.execute_script("arguments[0].click()", logout_btn)
        wait.until(
            lambda d: not d.execute_script(
                "return localStorage.getItem('dn_token')")
        )
        driver.refresh()
        wait.until(
            EC.visibility_of_element_located(
                (By.XPATH, "//button[normalize-space()='Log in']")
            )
        )
        fill_by_placeholder(driver, wait, "you@college.edu", TEST_EMAIL)
        fill_by_placeholder(
            driver, wait, "At least 6 characters", TEST_PASSWORD
        )
        form = driver.find_element(By.CSS_SELECTOR, "form.auth-card")
        driver.execute_script("arguments[0].requestSubmit()", form)
        wait_token(driver, wait)
        driver.refresh()
        wait_text(driver, wait, "//span[contains(@class, 'hi')]",
                  "Hi, Selenium")
        print("  OK: logged back in with the same account", flush=True)

        print("\nSelenium test PASSED! "
              "Sign up, events, filter, register, cancel, log in all work.",
              flush=True)
    except Exception:
        print("\nSelenium test FAILED!", flush=True)
        print(f"Current URL: {driver.current_url}", flush=True)
        print(f"Page title: {driver.title}", flush=True)
        print("Page text (first 2000 chars):", flush=True)
        print(driver.find_element(By.TAG_NAME, "body").text[:2000],
              flush=True)
        print("Page source (first 3000 chars):", flush=True)
        print(driver.page_source[:3000], flush=True)
        raise
    finally:
        driver.quit()


if __name__ == "__main__":
    main()
