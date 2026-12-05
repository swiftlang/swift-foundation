# How the fixed month calendars work

A guide to the calendars that have fixed months.

## What "fixed month" means

Each of these calendars has a fixed number of months in every year and never adds a leap month. The month lengths come from a formula, a table, or the sun and the moon. In Coptic, Ethiopic, Persian, Indian, civil and tabular, each month has a known length, and at most one month changes length in a leap year. Umm al-Qura also uses a table of months. `.islamic` takes its months from the moon (see "The Islamic calendars"), and the four Hindu solar calendars take them from the sun (see "The Hindu solar calendars").

This is the opposite of the Chinese calendar. Read `Chinese_Calendar_Math.md` and `Chinese_Family_Calendars.md` for that group.

## The rules

The **extended year** counts years in one run across all eras.

| | Coptic and Ethiopic (3 calendars) | Persian | Indian | Islamic (3 calendars) |
|---|---|---|---|---|
| Months | 13 | 12 | 12 | 12 |
| Month lengths | Months 1 to 12 have 30 days. Month 13 has 5 days, or 6 in a leap year | Months 1 to 6 have 31 days. Months 7 to 11 have 30. Month 12 has 29 days, or 30 in a leap year | Month 1 has 30 days, or 31 in a leap year. Months 2 to 6 have 31. Months 7 to 12 have 30 | The odd months have 30 days and the even months have 29. Month 12 has 30 days in a leap year |
| Leap year | Every fourth year | 8 leap years in every 33, with corrections after year 1502 | The Gregorian year 78 years later is a leap year | 11 leap years in every 30 |
| Year 1 starts on | See below | Gregorian 21 March 622 | Gregorian 22 March 79 | Gregorian 19 July 622, or 18 July 622 for tabular |

The three Coptic and Ethiopic calendars use the same rules. They differ in where year 1 starts and in how they count eras:

* **Coptic:** year 1 starts on 29 August 284 in the Julian calendar. Era 1 counts forward. Era 0 counts backward from the year before year 1.
* **Amete Mihret:** year 1 starts on 29 August 8 in the Julian calendar. Era 1 is Amete Mihret. Years before it belong to era 0, which is Amete Alem.
* **Amete Alem:** year 1 is 5500 years before Amete Mihret year 1, so Amete Mihret year 1 is Amete Alem year 5501. It has one era.

## The Persian correction table

The 33 year rule is an approximation. The official calendar of Iran starts the year on the day of the March equinox in Tehran. The rule drifts away from the equinox slowly.

A table of 78 years, from 1502 to 2987, moves the start of some years by one day. For each year in the table, that year is not a leap year, and the next year is one. So the next year starts one day earlier. The first change is Persian year 1503, which starts on 20 March 2124 and not on 21 March.

## The Islamic calendars

The civil and tabular calendars use the same 30 year cycle. In each cycle, the years 2, 5, 7, 10, 13, 16, 18, 21, 24, 26 and 29 are leap years. The tabular calendar starts one day earlier, so the same year, month and day is one day earlier.

Umm al-Qura is the calendar of Saudi Arabia. For the years 1300 to 1600 AH, we look up the length of each month and the first day of each year in a table. The table holds the data of King Abdulaziz City for Science and Technology (KACST). In these years, a month has 29 or 30 days with no fixed pattern. Outside these years, Umm al-Qura uses the civil rules.

`.islamic` takes its months from the moon. A month starts on the first day whose 00:00 UTC comes after the new moon. The new moon comes from a simple model of the sun and the moon, after Duffett-Smith, "Practical Astronomy with your Calculator". For 1899 to 2100, a table of small corrections to the sun makes it more exact. A month has 29 or 30 days, and year 1 starts on Gregorian 18 July 622. The date comes from the local day, so every hour of a local day has the same date.

## The Hindu solar calendars

Tamil, Bangla, Odia and Malayalam are solar calendars. A month starts when the sun enters a sign of the sidereal zodiac. This moment is the sankranti. A month has 29 to 32 days, and a year has 365 or 366 days.

Each calendar has its own rule for the day on which a month starts. A sankranti early enough in the day starts the month on that day, and a later one starts it on the next day. Tamil uses sunset, Malayalam the afternoon, Odia a time late in the evening, and Bangla a time early in the morning.

* **Tamil:** the year starts in mid April, when the sun enters Mesha. The years count in the Saka era.
* **Bangla:** the year starts in mid April, when the sun enters Mesha. The years count in the Bangabda era. Bangla follows the traditional astronomy of the Surya Siddhanta.
* **Odia:** the year starts in mid September, when the sun enters Kanya. The years count in the Amli era.
* **Malayalam:** the year starts in mid August, when the sun enters Simha. The years count in the Kollam era.

The month starts depend on the place, because sunrise, sunset and the local time change with it.

## Eras and quarters

* **Era and year:** each era and year names one extended year. Persian, Indian, Amete Alem, the Islamic and the Hindu solar calendars have one era. Their years can go below 1 without a change of era, except for Amete Alem.
* **Quarters:** the fourth quarter takes the thirteenth month of the Coptic and Ethiopic calendars.
* **Era start:** era 1 of Coptic and Amete Mihret, and the one era of Amete Alem, Persian, Indian, the Islamic and the Hindu solar calendars, start on day 1 of year 1. Era 0 of Coptic and Amete Mihret ends where era 1 starts. For Persian, Indian, the Islamic and the Hindu solar calendars, the years before year 1 belong to no era interval.
