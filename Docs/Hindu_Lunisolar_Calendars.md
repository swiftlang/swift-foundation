# How the Hindu lunisolar calendars work

A guide to five calendars with the same structure: Kannada, Marathi, Telugu, Gujarati and Vikram. `Hindu_Calendar_Math.md` explains the astronomy behind them.

## Months from the moon

A month is one cycle of the moon. In Kannada, Marathi, Telugu and Gujarati it runs from one new moon to the next. In Vikram it runs from one full moon to the next.

The twelve months are Chaitra, Vaishakha, Jyeshtha, Ashadha, Shravana, Bhadrapada, Ashvina, Kartika, Margashirsha, Pausha, Magha and Phalguna. A month takes its name from the sign of the zodiac in which the sun stands at its new moon.

## Leap months and lost months

Twelve months of the moon are about 11 days shorter than a year of the sun. So about every third year has a leap month. It comes before the regular month of the same name, and it has `isLeapMonth`.

Very rarely the sun enters two signs within one month. Then one month name does not occur in that year.

## Days from the tithi

The cycle of the moon has 30 steps, the tithis. The first 15 are the bright half, when the moon grows, and the last 15 are the dark half. The number of a day is the tithi at its sunrise.

A tithi can be shorter or longer than a day. So two things happen:

* A tithi that starts after one sunrise and ends before the next has no day. The month then has no day with that number.
* A tithi that lasts over two sunrises has two days with the same number. The second one has `isRepeatedDay`.

A month has 29 or 30 days. Their numbers run from 1 to 30, with these gaps and repeats.

## The month from full moon to full moon

In Vikram a month starts on the day after the full moon. The dark half comes first, as days 1 to 15, and the bright half follows, as days 16 to 30. The dark half has the name of the month that starts two weeks later in the other four calendars.

A leap month is not divided. It keeps the order of the other calendars: the bright half is days 1 to 15, and the dark half is days 16 to 30. It falls between the two halves of its regular month. So that regular month has two parts: its dark half before the leap month and its bright half after it.

## Years

All five calendars have one era. A year has 12 or 13 months, so about 354 or 384 days. When a year starts with a leap month, the leap month is its first month.

* **Kannada, Marathi, Telugu:** the Saka era. The year starts with Chaitra, in March or April.
* **Gujarati:** the Vikram era. The year starts with Kartika, in October or November, and Kartika is month 1.
* **Vikram:** the Vikram era. The year starts with Chaitra, on the day after the full moon in March.

## The place

Sunrise comes at a different moment in each place, so the number of a day can differ between two places. The dates follow the place of the calendar's time zone and locale.

## Dates in Foundation

* `date(from:)` with a day number that the month does not have gives the day before it, or the first day of the month. With `isRepeatedDay` it gives the second of two days with the same number.
* Adding months moves by that many cycles of the moon and keeps the tithi.
* The day of the year counts from the first day of the year.
* In Vikram, each part of a divided month is its own month interval.
