# Hotel Booking System: Database

A relational database for running a small hotel: rooms, clients, reservations, extra services, payments, housekeeping, maintenance and reviews. Built in **MySQL/MariaDB**, with the business logic in **stored procedures**, **functions** and **views**, so the database itself enforces the hotel's rules.

## NOTE:
This was built during my 3rd semester in the University of Prishtina. I decided to share this in GitHub in my 5th semester. I only used Claude to make a repository out of it, **THE ACTUAL DATABASE CODE WAS NOT MADE WITH CLAUDE**.

## What's inside

- **11 tables** with primary and foreign keys, `CHECK` constraints and indexes
- **5 stored procedures** for the core hotel workflows
- **1 function** that calculates room cost
- **6 views** for front-desk lists and management reports
- Sample data to try it out (fictional clients, staff, rooms and reservations)

## Schema

| Table | Purpose |
|---|---|
| `roomtype` | Room categories (Economy → Suite) and their base price per night |
| `room` | Individual rooms, floor and status (`Available`, `Occupied`, `Being Cleaned`, `Under Maintenance`) |
| `client` | Guests, contact details and loyalty points |
| `reservation` | Bookings: dates, status (`Active`, `Cancelled`, `Completed`), price, discount, special requests |
| `service` | Extras such as breakfast, spa, laundry, airport transfer |
| `reservationservice` | Services added to a reservation, with the price at the time of ordering |
| `payment` | Payments per reservation and method |
| `staff` | Employees and their roles |
| `cleaningschedule` | Housekeeping tasks per room and staff member |
| `roommaintenance` | Maintenance issues and their progress |
| `review` | Guest ratings (1–5) and comments per reservation |

## Business logic

### Stored procedures

| Procedure | What it does |
|---|---|
| `sp_CreateReservation` | Checks that the room is free for the requested dates (rejects overlapping bookings), calculates the price, applies a discount and creates the reservation |
| `sp_AddService` | Adds a service to a reservation and records its current price, so later price changes don't alter past bills |
| `sp_CheckIn` | Marks the room as occupied |
| `sp_CheckOut` | Adds up room and service costs, marks the room for cleaning, completes the reservation and returns an invoice |
| `sp_CancelReservation` | Cancels a reservation, unless check-in is less than a day away |

Rule violations raise an error with `SIGNAL SQLSTATE '45000'` and a readable message.

### Function

- `fn_CalculateRoomCost(room, check-in, check-out)` returns the base price × number of nights (minimum one night).

### Views

| View | Shows |
|---|---|
| `vw_available_rooms_today` | Rooms that can be booked right now, with type and price |
| `vw_reservation_details` | Every reservation with client name, room and type |
| `vw_client_history` | Each client's past and upcoming stays |
| `vw_daily_notifications` | Check-ins and check-outs happening tomorrow |
| `vw_room_occupancy` | Occupancy percentage per room type |
| `vw_room_revenue_report` | Revenue and number of stays per month and room type |

## Running it

Import `hbs_database.sql` into MySQL or MariaDB, using phpMyAdmin (XAMPP) or the command line:

```bash
mysql -u root -e "CREATE DATABASE hbs_database"
mysql -u root hbs_database < hbs_database.sql
```

## Example usage

```sql
-- Book room 1 for client 3 for three nights with a 10% discount
CALL sp_CreateReservation(3, 1, '2027-01-10', '2027-01-13', 10, NULL);

-- Add two breakfasts, check in, then check out and get the invoice
CALL sp_AddService(12, 1, 2);
CALL sp_CheckIn(12);
CALL sp_CheckOut(12);

-- Reports
SELECT * FROM vw_room_occupancy;
SELECT * FROM vw_room_revenue_report;
```
