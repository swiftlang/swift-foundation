# How the Hindu calendar math works

A guide to the astronomy behind `_CalendarEphemeris` and `_CalendarLocation` in `Calendar_Astronomy.swift`, and the rules in `_CalendarFixedMonth.HinduSolar` in `Calendar_FixedMonth.swift` and in `_CalendarHinduLunisolar` in `Calendar_HinduLunisolar.swift`. It covers the four solar calendars (Tamil, Bangla, Odia and Malayalam) and the five lunisolar calendars (Kannada, Marathi, Telugu, Gujarati and Vikram). Everything here comes from published formulas. The sources are listed at the end.

## Why there is astronomy at all

Most calendars are arithmetic: you can compute any date with integer arithmetic on a fixed pattern of month lengths and leap rules. The Hindu solar calendars are not. A month is the time the sun spends in one sign of the zodiac, and the sun does not move at a constant speed along its path. It is fastest in early January, when the Earth is closest to it, and slowest in early July. So a month has 29 to 32 days, and which months are long changes slowly over the centuries.

Three things decide a date:

* The **sankranti**, the moment when the sun enters a sign. Each sign is 30 degrees wide, so there are twelve sankrantis in a year.
* The **sidereal zodiac**. The signs are measured against the stars, not against the vernal equinox. The equinox moves slowly along the zodiac (the precession of the Earth's axis), so the two zodiacs drift apart by about one degree in 72 years. The angle between them is the **ayanamsa**, about 24 degrees today.
* The **critical time**, a moment of each civil day that decides whether a sankranti on that day starts the month on that day or on the next one. Each calendar has its own critical time. Tamil and Malayalam take it from sunset and sunrise, Odia and Bangla from the local clock. So the dates depend on the place.

So to produce a date you have to know where the sun stands against the stars, to a small fraction of a minute of time, and when the sun rises and sets at the place. That is what `_CalendarEphemeris` computes.

The lunisolar calendars need the moon too. A month runs from one new moon or full moon to the next. The number of a day is the **tithi** at its sunrise, the phase of the moon in thirty steps. `Hindu_Lunisolar_Calendars.md` explains these calendars, and the sections on the moon below explain their math.

Two practical notes before the math:

* There is no table of month starts. Every month start comes from the astronomy at run time. Small caches (`CalendarValueCache`) keep the last days, months, sankrantis and year starts, so that consecutive dates do not repeat the work.
* The astronomy is general. It answers "where is the sun", "when does the sun rise or set here" and "where is the observer", with no calendar specific logic. The Hindu rules sit on top, in `_CalendarFixedMonth.HinduSolar`.

## How time is represented

Inside the ephemeris a moment is a **Julian day**: a `Double` counting days from noon on January 1, 4713 BCE in the proleptic Julian calendar, the usual time scale of astronomy. A Julian day ending in .5 is midnight in Universal Time, and `2451545.0` (J2000) is noon on January 1, 2000.

**J2000** is the standard reference moment of astronomy: January 1, 2000, at 12:00 dynamical time. It is `julianDayJ2000` as a Julian day, and `_CalendarAstronomy.j2000` is the same moment in Rata Die days. The code uses it in two ways. The series take their time as centuries or millennia from J2000. And "the equinox of J2000" is the direction of the vernal equinox at that moment: the planetary series measures its longitudes from that fixed direction, and precession then moves them to the equinox of the date (see "Where the sun is").

The calendar rules use Julian days at 0h UT that stand for local civil dates. Rata Die day D is the Julian day D + 1721424.5, the same day numbers that the other calendars in Foundation use. `gregorianYearAndMonth(julianDay:)` (Meeus, chapter 7) turns a Julian day into a year and month in the proleptic Gregorian calendar, also before 1582, so there is no jump at the calendar reform.

## Two time scales, and why the code converts between them

As in the Chinese calendar, the series of the sun are written in **dynamical time**, a uniform time scale, and civil time is **universal time**, which follows the slightly irregular rotation of the Earth. The difference is **delta T**.

Delta T comes from `_CalendarAstronomy.ephemerisCorrection`, the same function that the Chinese calendar uses:

* From 1900 to 2050 it interpolates in a table of yearly values: the measured values up to 2023, and predictions after that. The 151 values are stored in milliseconds as changes from the year before, which fits each one into an `Int16`.
* Before 1900 and after 2050 it uses the polynomials of Espenak and Meeus, which follow the historical record of delta T and, far from the present, the parabola of Morrison and Stephenson, `-20 + 32 * u * u` seconds, where `u` is the number of centuries from 1820.

`solarPosition(julianDay:)` and `ayanamsa(julianDay:)` take a moment in universal time, add delta T, and evaluate their series in dynamical time. Every result comes back on the universal time scale of the input, so the calendar rules never have to think about the distinction.

## Where the sun is: solar longitude

`solarPosition(julianDay:)` returns the apparent position of the sun as seen from the center of the Earth: its longitude, its declination and its right ascension. The longitude comes from the motion of the Earth around the sun, in six steps.

**1. The planetary series.** `barycenterLongitude(julianDayTT:)` evaluates Moshier's truncation of the VSOP87 theory of Bretagnon and Francou: 134 periodic terms and one polynomial for the heliocentric longitude of the barycenter of the Earth and the Moon, referred to the equinox of J2000.

```
L = sum over terms of  C(t) * cos(argument) + S(t) * sin(argument)
```

Each argument is a sum of integer multiples of the mean longitudes of the planets, and `C` and `S` are short polynomials in `t`, the time in millennia from J2000. The terms carry the pull of the other planets on the Earth. To keep this fast, the code computes one sine and one cosine for each planet and builds all multiples and sums from them with the angle addition formulas, instead of calling `sin` and `cos` for each term.

**2. Precession to the equinox of the date.** The series refers to the equinox of J2000. Adding `(5029.0966 + 1.11113 T - 0.000006 T^2) T` arcseconds, with `T` in centuries, moves it to the equinox of the date. That is about 50 arcseconds a year.

**3. From the barycenter to the Earth.** The Moon moves the Earth around their common center of mass. `earthCorrection(julianDayTT:barycenterLongitude:)` computes the Moon's position from a short lunar theory (its main terms) and the mass ratio of the Moon to the Earth. Seen from the sun, this moves the Earth by up to about 6 arcseconds.

**4. From the Earth to the sun.** The sun is opposite the Earth, so 180 degrees are added.

**5. Nutation.** The Earth's axis also wobbles, with a main period of 18.6 years. `nutation(julianDayTT:)` adds the nutation in longitude from the 13 largest terms of the IAU 1980 series, up to about 17 arcseconds.

**6. Aberration.** The sun appears displaced by the Earth's own motion, because light takes time to arrive. This is a constant −20.496 arcseconds.

The result is the **apparent tropical longitude**, measured from the vernal equinox of the date. For sunrise and sunset the code also needs the declination and the right ascension. They come from the longitude and the obliquity of the ecliptic (Laskar's formula for the mean obliquity, plus the nutation in obliquity).

## The sidereal zodiac: the ayanamsa

The calendars measure the sun against the stars, so the code subtracts the ayanamsa from the tropical longitude. `siderealSolarLongitude(julianDay:)` does exactly that.

`ayanamsa(julianDay:)` computes the **Lahiri ayanamsa**, which the Calendar Reform Committee of India recommended in 1955. It is defined by its value at one moment: 23.245524743 degrees at 1956 September 22 (Julian day 2435553.5). For any other moment the code takes the direction of the vernal equinox of that moment, moves it back to the 1956 epoch with the IAU 1976 precession of Lieske (`precessed(_:julianDay:forward:)`, through J2000), and measures how far it has moved along the ecliptic of the epoch. The ayanamsa is that distance added to the value at the epoch.

`ayanamsa` returns the mean value, without nutation, and `siderealSolarLongitude` subtracts it from the apparent longitude, which includes nutation.

## The Surya Siddhanta sun, for Bangla

Bangla follows the traditional astronomy of the **Surya Siddhanta** instead of the modern sun. `suryaSiderealSolarLongitude(julianDay:)` follows the presentation of Reingold and Dershowitz:

* A **mean position** that moves uniformly through the sidereal year of the Surya Siddhanta, 365 + 279457/1080000 days. It counts from the epoch of creation of the text, 1,955,880,000 sidereal years before the start of the Kali Yuga (Rata Die −1132959, in 3102 BCE).
* An **epicycle correction**, the traditional equation of the center. Its size is 14/360 of the radius, reduced by up to 1/42 of itself as the sun moves through its anomalistic year.
* The **traditional sine table**: 3438 times the sine of each multiple of 3.75 degrees, rounded as in the text, with straight line interpolation between the entries. The correction is always smaller than the first entry, so the inverse sine is a straight line through the first step of the table.

This longitude is already sidereal, so no ayanamsa is subtracted. Bangla also needs no sunrise or sunset, because its critical time comes from the clock.

## Sunrise and sunset

`riseOrSet(after:longitude:latitude:rising:)` returns the first sunrise or sunset at or after a moment, at a place. It follows Meeus, chapter 15:

1. A **first estimate** from the position of the sun at noon UT: the hour angle at which the sun reaches the horizon, from its declination and the latitude, and the time of its transit, from its right ascension and the apparent sidereal time at 0h UT (the mean sidereal time plus the nutation term).
2. **Refinement**: at the estimated moment the code computes the true position of the sun and its altitude, and corrects the moment by Newton steps. It stops when a step is smaller than 0.0000001 days, under a hundredth of a second.

Sunrise and sunset are the moments when the **upper edge** of the sun touches the horizon, as an observer sees it. The air bends the light near the horizon, so the sun is visible before it is geometrically above the horizon. With Sinclair's formula for the refraction at standard pressure (1013.25 hPa) and 0 °C, the refraction is 36.74 arcminutes. Together with the radius of the sun's disk, 16 arcminutes, the center of the sun is 52.74 arcminutes below the horizon at sunrise and sunset. The place has no altitude and no dip of the horizon.

Sunrise and sunset are most of the work for a Tamil or Malayalam date. So the function first estimates which UT date holds the next event, and refines only that one. Where the sun does not rise or set on a day, the function returns 0.

## From a sankranti to a month start

With the sidereal sun and the critical times available, the calendar rules are short.

**The sankranti.** `sankranti(near:longitude:surya:)` finds the moment when the sidereal longitude of the sun reaches a multiple of 30 degrees. It bisects within 20 days of a guess, or further back when the sun is already past the sign, and stops when the interval is under 1 millisecond.

**The critical time.** `criticalTime(_:day:sign:at:)` gives the moment of a civil day that decides the day:

* **Tamil:** 9.5 minutes before sunset.
* **Malayalam:** 9.5 minutes before the end of the third fifth of the daytime, that is sunrise plus 3/5 of the time from sunrise to sunset.
* **Odia:** 22:12 local time.
* **Bangla:** 04:35:35 local time (4.593 hours after midnight). For the sankranti of Simha it is 03:49:48 (3.830 hours).

**The first day of a month.** `startDay(ofSankranti:sign:_:at:)` takes the civil day of the sankranti in local time. If the sankranti comes at or before the critical time of that day, the month starts on that day. Otherwise it starts on the next day.

**The month of a day.** `monthOfDay(_:critical:_:at:)` looks at the sun at the critical time of the day. Its sign is the month, unless the sankranti of that sign starts the month only after this day, and then the day still belongs to the month before.

**The year.** The year starts with the month of its first sign: Mesha (in mid April) for Tamil and Bangla, Kanya (in mid September) for Odia, and Simha (in mid August) for Malayalam. The year number is the Gregorian year minus a fixed number, one number on and after the year start and one before it: 78 and 79 for Tamil (the Saka era), 593 and 594 for Bangla (the Bangabda), 592 and 593 for Odia (the Amli era), and 824 and 825 for Malayalam (the Kollam era). `year(ofDay:critical:_:at:)` finds the day that the sankranti of the first sign starts in the Gregorian year of the day, and picks the number.

## Where the moon is: lunar longitude

`lunarLongitude(julianDay:)` returns the apparent longitude of the moon. It is Moshier's fit of the lunar theory ELP 2000-85 of Chapront-Touzé and Chapront to the DE404 ephemeris of the Jet Propulsion Laboratory.

* **Mean elements.** `MoonElements` holds five angles that grow almost uniformly with time. They are the mean longitude of the moon, its mean anomaly, the mean anomaly of the sun, the mean elongation and the argument of latitude. It also holds the mean longitudes of Venus, the Earth, Mars, Jupiter and Saturn.
* **Periodic terms.** 118 terms have a fixed size, 38 grow in proportion to time, and 25 grow with its square. Each one is the sine of a sum of small multiples of four mean elements. As for the sun, the code computes one sine and one cosine for each element and builds the rest with the angle addition formulas. A term is stored as four small multiples and one integer amplitude, in 8 bytes.
* **Planetary terms.** 50 more terms carry the pull of the planets on the moon.
* **Corrections.** The light takes about 1.3 seconds from the moon, so the moon is seen where it was then. The nutation is the one of the sun, so both longitudes refer to the same equinox.

## The phase, the tithi and the new moon

`lunarPhase(julianDay:)` is how far the moon is ahead of the sun: 0 degrees at the new moon, 180 at the full moon, and on to 360. A **tithi** is one thirtieth of that circle, 12 degrees, so the tithi at a moment is the phase divided by 12, counted from 1. A tithi lasts from about 20 to 27 hours, because the moon does not move at a constant speed.

`lunarPhaseMoment(_:near:points:)` finds the moment when the phase reaches a value, for example a new moon. It computes the phase at points half a day apart around a guess. A polynomial through them gives the time for a phase (an inverse Lagrange interpolation). 9 points serve a guess that is up to 2 days off. The new moons of a year come one after the other. So each guess is within a third of a day, and 5 points are enough.

## From a new moon to a lunisolar month

**The first day of a month.** A lunation starts on the first civil day whose sunrise comes after the new moon.

**The name of a month.** The month takes its number from the sidereal sign in which the sun stands at the new moon. Chaitra goes with Meena, Vaishakha with Mesha, and so on. When the sun stands in the same sign at the next new moon, no sankranti falls in the lunation. It is then a leap month, with the name of the month after it. When two sankrantis fall in one lunation, the year loses a month name.

**The day number.** The number of a day is the tithi at its sunrise. So the fields of a day come from the day and its own lunation (`lunarDate`), without the rest of the year.

**The year.** The Saka year comes from the count of sidereal years since the start of the Kali Yuga, moved so that the year changes with Chaitra. A Vikram year is the Saka year plus 135. Gujarati changes the year with Kartika. In Vikram a month is the dark half of one lunation and the bright half of the next. The year changes with the dark half before Chaitra.

**The months of a year.** The day of the year, the weeks, the intervals and `date(from:)` need all months of a year. `year(_:_:at:)` builds them from the new moons of the year, and a cache keeps the last years.

## The place

The critical times and the tithi at sunrise depend on sunrise, sunset and the local day, so every calendar instance has a `_CalendarLocation`: a latitude, a longitude (east positive) and the standard offset of its time zone. `_CalendarLocation(timeZone:locale:at:fallback:)` finds it in four steps:

1. The **point of the time zone**, when the table has one. For example, `Asia/Kolkata` is Kolkata.
2. A zone without a point (an offset such as `GMT+05:30`, an alias such as `US/Eastern`, or a link such as `Asia/Kuwait`): the first zone of the locale's country that has the same offset, else the point of the country.
3. A zone of another country: the point of its continent, the part of the zone name before "/".
4. Else the **fallback** of the calendar. For the Hindu calendars this is Ujjain (23.15 N, 75.7667 E, UTC+05:30), the traditional meridian of Indian astronomy.

The table holds the 35 countries where the Hindu calendars are used or have large communities abroad, the zones of each country by population, and the continents. Zone names are stored as 24 bit hashes (FNV-1a), and all values are packed into bits, so the whole table takes 1,104 bytes. Other calendars that depend on a place can add their countries.

The **standard offset** is the offset of the time zone without summer time. The local day of a sankranti and the clock times of Odia and Bangla use it all year. In New York, a Bangla month in July still starts by the clock of standard time. The civil date of a `Date` is still Foundation's normal local date, with summer time, in the calendar's time zone.

## Precision

All of this runs in `Double`. Three questions come up.

**Is the search precise enough to pick the right day?** Yes, with a wide margin. The sankranti search stops at 1 millisecond, and a sunrise or sunset at a hundredth of a second. A difference in the last bit of `sin` or `cos` on another platform moves these moments by microseconds. For a date to change, a sankranti would have to come within about a millisecond of a critical time. At Ujjain from 1900 to 2100, the closest sankranti comes 18 seconds from its critical time, and the test `hinduSolarMonthStartsNearTheCriticalTime` holds the closest case before and after each critical time (18 to 342 seconds).

**And the lunisolar dates?** A date can change only when a new moon or the end of a tithi comes as close to a sunrise as the error of the computation. The interpolation typically finds a new moon to about a hundredth of a second. That is measured against a bisection of the phase for the lunations from 1583 to 3000.

**Why not a table, as for the Chinese calendar?** Because the dates depend on the place. Each place has its own sunrise, sunset and local clock, so one table cannot serve every time zone. The caches make consecutive dates cheap instead.

**What the astronomy cannot promise.** The planetary series is a fit with a stated accuracy over a few thousand years around today, delta T after 2050 is an extrapolation, and before 1900 it rests on old observations with larger errors. Far from today the series are not sound. So before the year -9,999 and from the year 10,000 the sun and the moon move at their mean speeds. The sun then rises at 6:00 and sets at 18:00 local mean time, and months and years keep their usual lengths. Results far from the present are self consistent and reproducible, but they are not a claim about what an astronomer of that time would have recorded.

## Sources

All published, no proprietary material:

* Pierre Bretagnon and Gérard Francou, "Planetary theories in rectangular and spherical variables: VSOP87 solutions", Astronomy and Astrophysics 202 (1988). The series of the Earth, in the truncation of Stephen L. Moshier.
* Stephen L. Moshier, "Comparison of a 7000-year lunar ephemeris with analytical theory", Astronomy and Astrophysics 262 (1992). The fit of the moon to the DE404 ephemeris.
* Michelle Chapront-Touzé and Jean Chapront, "ELP 2000-85: a semi-analytical lunar ephemeris adequate for historical times", Astronomy and Astrophysics 190 (1988).
* Jean Meeus, *Astronomical Algorithms*, 2nd edition (1998). Julian days (chapter 7), sidereal time (chapter 12), sunrise and sunset (chapter 15), nutation and the obliquity of the ecliptic (chapter 22), the position of the sun (chapter 25).
* J. H. Lieske and others, "Expressions for the precession quantities based upon the IAU (1976) system of astronomical constants", Astronomy and Astrophysics 58 (1977).
* J. Laskar, "Secular terms of classical planetary theories using the results of general theory", Astronomy and Astrophysics 157 (1986). The mean obliquity.
* A. T. Sinclair, "The effect of atmospheric refraction on laser ranging data", NAO Technical Note 59 (1982).
* L. V. Morrison and F. R. Stephenson, "Historical values of the Earth's clock error ΔT and the calculation of eclipses", Journal for the History of Astronomy 35 (2004). The parabola of delta T.
* Edward M. Reingold and Nachum Dershowitz, *Calendrical Calculations*. The Surya Siddhanta model of the sun.
* Fred Espenak and Jean Meeus, delta T polynomial expressions, published by NASA Goddard Space Flight Center.
* Robert Sewell and Sankara Balkrishna Dikshit, *The Indian Calendar* (1896). The rules of the regional calendars.
