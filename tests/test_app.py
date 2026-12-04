

import os
from selenium import webdriver
from selenium.webdriver.chrome.options import Options

app_url = os.getenv("APP_URL", "http://localhost:80")

options = Options()
options.add_argument("--headless=new")
options.add_argument("--no-sandbox")
options.add_argument("--disable-dev-shm-usage")

driver = webdriver.Chrome(options=options)
try:
    driver.get(app_url)
    print("Page Title:", driver.title)
    assert len(driver.page_source) > 0, "Page failed to load!"
    print("Selenium test PASSED!")
finally:
    driver.quit()
