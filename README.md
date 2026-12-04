# Theatre

What your country's cinemas are showing now, and what opens there soon, on Droppy's shelf. Theatre lists theatrical releases only, so streaming and digital premieres never appear.

## What it does

- **A row of posters on the shelf.** The films showing in theatres now, most popular first. Beside another widget it shows the lead film.
- **Now playing and Upcoming.** Tap the card and the shelf opens into a browser with two tabs, each a grid of posters that keeps loading as you scroll.
- **A page for every film.** When it opens in your country, its length, certificate, score, genres, director and cast, with buttons for the trailer and its TMDB page.
- **A page for every actor.** Tap anyone in a film's cast for their photo, age, birthplace and biography, and every film they acted in or directed, newest first. Tap one of those films to open it.
- **Book in India.** With India picked and a city set, every film's page has District and BookMyShow buttons, and the browser has a button for every cinema in your city. District opens the film's own page when it has exactly one film by that title in your city; otherwise both open your city's films. Theatre shows which before you tap.

## How to use it

1. Get a free API key at [themoviedb.org](https://www.themoviedb.org/settings/api).
2. Open Theatre's page in Droppy's Settings, paste the key and press Save.
3. Open the shelf, press the grid button and pick Theatre. Tap the card for the browser, or a poster for that film.

## Settings

- **Country:** whose theatres Theatre lists. Automatic follows your Mac's region.
- **City (India):** the city the District and BookMyShow buttons open.
- **API key:** your TMDB v3 API key or v4 read access token. Remove deletes it.

## Privacy

Theatre asks for `network-client` to reach TMDB and District, and `expanded-surface` to open the browser on the shelf. Your key is stored in your Keychain and sent only to TMDB, with the country you picked; no film list is fetched until you add one. With India picked, Theatre downloads District's public city list (when you open its settings, at most once a week) and film list (when you open a film, at most once a day) from cdn.district.in to build the booking links, and keeps them in its own folder. Those requests carry nothing about you. Booking happens on District's and BookMyShow's own sites.

## Credits

Film data and images come from [The Movie Database (TMDB)](https://www.themoviedb.org). This product uses the TMDB API but is not endorsed or certified by TMDB.

Booking links open [District](https://www.district.in) and [BookMyShow](https://in.bookmyshow.com). Theatre is not affiliated with either.
