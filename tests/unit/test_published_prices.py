from pathlib import Path

from account_tiers import PAID_PRICE_CURRENCY, PAID_PRICES


def test_the_landing_page_shows_the_prices_the_app_charges():
    landing = (Path(__file__).parents[2] / 'client' / 'src' / 'content' / 'landing.md').read_text()

    assert PAID_PRICE_CURRENCY == 'usd'
    assert f"US${PAID_PRICES['month'] // 100} a month or US${PAID_PRICES['year'] // 100} a year" in landing
