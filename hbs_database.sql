-- phpMyAdmin SQL Dump
-- version 5.2.1
-- https://www.phpmyadmin.net/
--
-- Host: 127.0.0.1
-- Generation Time: Dec 06, 2026 at 08:13 PM
-- Server version: 10.4.32-MariaDB
-- PHP Version: 8.2.12

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Database: `hbs_database`
--

DELIMITER $$
--
-- Procedures
--
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_AddService` (IN `p_ReservationID` INT, IN `p_ServiceID` INT, IN `p_Quantity` INT)   BEGIN
    DECLARE v_ServicePrice DECIMAL(10, 2);
    
    SELECT Price INTO v_ServicePrice
    FROM service
    WHERE ServiceID = p_ServiceID;
    
    INSERT INTO reservationservice
        (ReservationID, ServiceID, Quantity, CurrentPrice)
    VALUES
        (p_ReservationID, p_ServiceID, p_Quantity, v_ServicePrice);
    
    SELECT 'Service added successfully.' AS Message;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_CancelReservation` (IN `p_ReservationID` INT)   BEGIN
    DECLARE v_CheckInDate DATE;
    
    SELECT CheckInDate INTO v_CheckInDate
    FROM reservation
    WHERE ReservationID = p_ReservationID;
    
    -- Check 24-hour cancellation rule (approximated using days)
    IF DATEDIFF(v_CheckInDate, NOW()) < 1 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cancellation is not allowed less than 24 hours before check-in.';
    ELSE
        UPDATE reservation
        SET Status = 'Cancelled'
        WHERE ReservationID = p_ReservationID;
        
        SELECT 'Reservation cancelled successfully.' AS Message;
    END IF;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_CheckIn` (IN `p_ReservationID` INT)   BEGIN
    DECLARE v_RoomID INT;
    
    SELECT RoomID INTO v_RoomID
    FROM reservation
    WHERE ReservationID = p_ReservationID;
    
    UPDATE room
    SET Status = 'Occupied'
    WHERE RoomID = v_RoomID;
    
    SELECT 'Check-in completed. The room is now occupied.' AS Message;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_CheckOut` (IN `p_ReservationID` INT)   BEGIN
    DECLARE v_RoomID INT;
    DECLARE v_RoomTotal DECIMAL(10, 2);
    DECLARE v_ServiceTotal DECIMAL(10, 2);
    DECLARE v_FinalTotal DECIMAL(10, 2);
    
    SELECT RoomID, TotalPrice INTO v_RoomID, v_RoomTotal
    FROM reservation
    WHERE ReservationID = p_ReservationID;
    
    -- Calculate total service cost
    SELECT IFNULL(SUM(CurrentPrice * Quantity), 0)
    INTO v_ServiceTotal
    FROM reservationservice
    WHERE ReservationID = p_ReservationID;
    
    -- Final total
    SET v_FinalTotal = v_RoomTotal + v_ServiceTotal;
    
    -- Update room status
    UPDATE room
    SET Status = 'Being Cleaned'
    WHERE RoomID = v_RoomID;
    
    -- Update reservation
    UPDATE reservation
    SET Status = 'Completed',
        TotalPrice = v_FinalTotal
    WHERE ReservationID = p_ReservationID;
    
    -- Display invoice
    SELECT 
        p_ReservationID AS InvoiceID,
        v_RoomTotal AS AccommodationCost_WithDiscount,
        v_ServiceTotal AS ServiceCost,
        v_FinalTotal AS TotalAmountDue;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_CreateReservation` (IN `p_ClientID` INT, IN `p_RoomID` INT, IN `p_CheckInDate` DATE, IN `p_CheckOutDate` DATE, IN `p_Discount` DECIMAL(5,2), IN `p_SpecialRequests` TEXT)   BEGIN
    DECLARE v_TotalPrice DECIMAL(10, 2);
    DECLARE v_Count INT;
    DECLARE v_ActualDiscount DECIMAL(5, 2);

    SET v_ActualDiscount = IFNULL(p_Discount, 0);

    -- Check room availability
    SELECT COUNT(*) INTO v_Count
    FROM reservation
    WHERE RoomID = p_RoomID
      AND Status = 'Active'
      AND (
            (p_CheckInDate >= CheckInDate AND p_CheckInDate < CheckOutDate) OR
            (p_CheckOutDate > CheckInDate AND p_CheckOutDate <= CheckOutDate) OR
            (p_CheckInDate <= CheckInDate AND p_CheckOutDate >= CheckOutDate)
          );

    IF v_Count > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'The room is not available for the selected dates.';
    ELSE
        -- Calculate base room cost
        SET v_TotalPrice = fn_CalculateRoomCost(p_RoomID, p_CheckInDate, p_CheckOutDate);
        
        -- Apply discount if any
        IF v_ActualDiscount > 0 THEN
            SET v_TotalPrice = v_TotalPrice - (v_TotalPrice * (v_ActualDiscount / 100));
        END IF;

        -- Create reservation
        INSERT INTO reservation
            (ClientID, RoomID, CheckInDate, CheckOutDate, Status, TotalPrice, Discount, SpecialRequests)
        VALUES
            (p_ClientID, p_RoomID, p_CheckInDate, p_CheckOutDate,
             'Active', v_TotalPrice, v_ActualDiscount, p_SpecialRequests);
        
        SELECT 'Reservation created successfully.' AS Message;
    END IF;
END$$

--
-- Functions
--
CREATE DEFINER=`root`@`localhost` FUNCTION `fn_CalculateRoomCost` (`p_RoomID` INT, `p_CheckInDate` DATE, `p_CheckOutDate` DATE) RETURNS DECIMAL(10,2) DETERMINISTIC READS SQL DATA BEGIN
    DECLARE v_BasePrice DECIMAL(10, 2);
    DECLARE v_Days INT;
    
    -- Get the base price of the room
    SELECT rt.BasePrice INTO v_BasePrice
    FROM room r
    JOIN roomtype rt ON r.RoomTypeID = rt.RoomTypeID
    WHERE r.RoomID = p_RoomID;
    
    -- Calculate number of nights (DATEDIFF returns days)
    SET v_Days = DATEDIFF(p_CheckOutDate, p_CheckInDate);
    
    IF v_Days <= 0 THEN 
        SET v_Days = 1; 
    END IF;
    
    RETURN v_BasePrice * v_Days;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `cleaningschedule`
--

CREATE TABLE `cleaningschedule` (
  `CleaningID` int(11) NOT NULL,
  `RoomID` int(11) NOT NULL,
  `StaffID` int(11) NOT NULL,
  `ScheduledDate` date NOT NULL,
  `Status` varchar(20) DEFAULT 'Scheduled' CHECK (`Status` in ('Scheduled','Completed','Cancelled'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `cleaningschedule`
--

INSERT INTO `cleaningschedule` (`CleaningID`, `RoomID`, `StaffID`, `ScheduledDate`, `Status`) VALUES
(1, 4, 2, '2025-12-17', 'Completed'),
(2, 2, 4, '2025-12-17', 'Completed'),
(3, 7, 2, '2025-12-18', 'Scheduled');

-- --------------------------------------------------------

--
-- Table structure for table `client`
--

CREATE TABLE `client` (
  `ClientID` int(11) NOT NULL,
  `FirstName` varchar(100) NOT NULL,
  `LastName` varchar(100) NOT NULL,
  `PhoneNumber` varchar(20) DEFAULT NULL,
  `Email` varchar(100) DEFAULT NULL,
  `Address` varchar(255) DEFAULT NULL,
  `LoyaltyPoints` int(11) DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `client`
--

INSERT INTO `client` (`ClientID`, `FirstName`, `LastName`, `PhoneNumber`, `Email`, `Address`, `LoyaltyPoints`) VALUES
(1, 'Ilir', 'Prifti', '0691111111', 'ilir.p@email.com', 'Tirana', 50),
(2, 'Ana', 'Kelmendi', '0692222222', 'ana.k@email.com', 'Pristina', 120),
(3, 'Mark', 'Smith', '0044123456', 'mark.s@email.com', 'London', 10),
(4, 'Elena', 'Rossi', '0039123456', 'elena.r@email.com', 'Rome', 30),
(5, 'Gezim', 'Shala', '0693333333', 'gezim.s@email.com', 'Durres', 0),
(6, 'John', 'Doe', '0015551234', 'john.doe@email.com', 'New York', 200);

-- --------------------------------------------------------

--
-- Table structure for table `payment`
--

CREATE TABLE `payment` (
  `PaymentID` int(11) NOT NULL,
  `ReservationID` int(11) NOT NULL,
  `Amount` decimal(10,2) NOT NULL,
  `PaymentMethod` varchar(50) NOT NULL,
  `PaymentDate` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `payment`
--

INSERT INTO `payment` (`PaymentID`, `ReservationID`, `Amount`, `PaymentMethod`, `PaymentDate`) VALUES
(1, 1, 300.00, 'Credit Card', '2025-12-17 19:07:50'),
(2, 2, 505.00, 'Credit Card', '2025-12-17 19:07:50'),
(3, 3, 750.00, 'Cash', '2025-12-17 19:07:50'),
(4, 4, 100.00, 'Credit Card', '2025-12-17 19:07:50');

-- --------------------------------------------------------

--
-- Table structure for table `reservation`
--

CREATE TABLE `reservation` (
  `ReservationID` int(11) NOT NULL,
  `ClientID` int(11) NOT NULL,
  `RoomID` int(11) NOT NULL,
  `CheckInDate` date NOT NULL,
  `CheckOutDate` date NOT NULL,
  `ReservationDate` datetime DEFAULT current_timestamp(),
  `Status` varchar(20) DEFAULT 'Active' CHECK (`Status` in ('Active','Cancelled','Completed')),
  `TotalPrice` decimal(10,2) DEFAULT NULL,
  `Discount` decimal(5,2) DEFAULT 0.00,
  `SpecialRequests` text DEFAULT NULL
) ;

--
-- Dumping data for table `reservation`
--

INSERT INTO `reservation` (`ReservationID`, `ClientID`, `RoomID`, `CheckInDate`, `CheckOutDate`, `ReservationDate`, `Status`, `TotalPrice`, `Discount`, `SpecialRequests`) VALUES
(1, 1, 1, '2025-11-27', '2025-12-02', '2025-12-17 19:07:50', 'Completed', 250.00, 0.00, NULL),
(2, 2, 3, '2025-12-02', '2025-12-07', '2025-12-17 19:07:50', 'Completed', 400.00, 0.00, NULL),
(3, 6, 9, '2025-12-12', '2025-12-15', '2025-12-17 19:07:50', 'Completed', 750.00, 0.00, NULL),
(4, 2, 7, '2025-12-16', '2025-12-21', '2025-12-17 19:07:50', 'Active', 400.00, 0.00, NULL),
(5, 4, 2, '2025-12-15', '2025-12-20', '2025-12-17 19:07:50', 'Active', 250.00, 0.00, NULL),
(6, 5, 10, '2025-12-16', '2025-12-18', '2025-12-17 19:07:50', 'Active', 500.00, 0.00, NULL),
(7, 3, 5, '2025-12-22', '2025-12-24', '2025-12-17 19:07:50', 'Cancelled', 160.00, 0.00, NULL),
(8, 1, 2, '2025-12-27', '2025-12-29', '2025-12-17 19:07:50', 'Cancelled', 100.00, 0.00, NULL),
(9, 6, 11, '2025-12-27', '2026-01-01', '2025-12-17 19:07:50', 'Active', 360.00, 10.00, 'Late check-out required'),
(10, 2, 5, '2026-01-06', '2026-01-11', '2025-12-17 19:07:50', 'Active', 400.00, 0.00, 'Early check-in at 10:00 AM'),
(11, 3, 8, '2025-12-18', '2025-12-22', '2025-12-17 19:07:50', 'Active', 480.00, 0.00, NULL);

-- --------------------------------------------------------

--
-- Table structure for table `reservationservice`
--

CREATE TABLE `reservationservice` (
  `ReservationServiceID` int(11) NOT NULL,
  `ReservationID` int(11) NOT NULL,
  `ServiceID` int(11) NOT NULL,
  `Quantity` int(11) DEFAULT 1,
  `ServiceDate` datetime DEFAULT current_timestamp(),
  `CurrentPrice` decimal(10,2) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `reservationservice`
--

INSERT INTO `reservationservice` (`ReservationServiceID`, `ReservationID`, `ServiceID`, `Quantity`, `ServiceDate`, `CurrentPrice`) VALUES
(1, 1, 1, 5, '2025-12-17 19:07:50', 10.00),
(2, 2, 3, 1, '2025-12-17 19:07:50', 45.00),
(3, 2, 2, 1, '2025-12-17 19:07:50', 60.00),
(4, 4, 1, 3, '2025-12-17 19:07:50', 10.00),
(5, 4, 6, 2, '2025-12-17 19:07:50', 20.00);

-- --------------------------------------------------------

--
-- Table structure for table `review`
--

CREATE TABLE `review` (
  `ReviewID` int(11) NOT NULL,
  `ReservationID` int(11) NOT NULL,
  `Rating` int(11) DEFAULT NULL CHECK (`Rating` between 1 and 5),
  `Comment` text DEFAULT NULL,
  `ReviewDate` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `review`
--

INSERT INTO `review` (`ReviewID`, `ReservationID`, `Rating`, `Comment`, `ReviewDate`) VALUES
(1, 1, 5, 'Excellent service!', '2025-12-17 19:07:50'),
(2, 2, 4, 'Very clean rooms, but noise from the street.', '2025-12-17 19:07:50'),
(3, 3, 5, 'Fantastic experience in the Suite.', '2025-12-17 19:07:50');

-- --------------------------------------------------------

--
-- Table structure for table `room`
--

CREATE TABLE `room` (
  `RoomID` int(11) NOT NULL,
  `RoomNumber` varchar(10) NOT NULL,
  `RoomTypeID` int(11) NOT NULL,
  `Floor` int(11) NOT NULL,
  `Status` varchar(20) DEFAULT 'Available' CHECK (`Status` in ('Available','Occupied','Under Maintenance','Being Cleaned'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `room`
--

INSERT INTO `room` (`RoomID`, `RoomNumber`, `RoomTypeID`, `Floor`, `Status`) VALUES
(1, '101', 1, 1, 'Available'),
(2, '102', 2, 1, 'Occupied'),
(3, '103', 2, 1, 'Available'),
(4, '104', 1, 1, 'Being Cleaned'),
(5, '201', 3, 2, 'Available'),
(6, '202', 3, 2, 'Under Maintenance'),
(7, '203', 3, 2, 'Occupied'),
(8, '204', 4, 2, 'Available'),
(9, '301', 5, 3, 'Available'),
(10, '302', 5, 3, 'Occupied'),
(11, '303', 4, 3, 'Available');

-- --------------------------------------------------------

--
-- Table structure for table `roommaintenance`
--

CREATE TABLE `roommaintenance` (
  `MaintenanceID` int(11) NOT NULL,
  `RoomID` int(11) NOT NULL,
  `Description` text NOT NULL,
  `StartDate` datetime DEFAULT current_timestamp(),
  `EndDate` datetime DEFAULT NULL,
  `Status` varchar(20) DEFAULT 'In Progress'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `roommaintenance`
--

INSERT INTO `roommaintenance` (`MaintenanceID`, `RoomID`, `Description`, `StartDate`, `EndDate`, `Status`) VALUES
(1, 6, 'Air conditioner issues', '2025-12-17 19:07:50', NULL, 'In Progress'),
(2, 1, 'Wall painting', '2025-12-07 19:07:50', NULL, 'Completed');

-- --------------------------------------------------------

--
-- Table structure for table `roomtype`
--

CREATE TABLE `roomtype` (
  `RoomTypeID` int(11) NOT NULL,
  `Name` varchar(50) NOT NULL,
  `Description` varchar(255) DEFAULT NULL,
  `BasePrice` decimal(10,2) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `roomtype`
--

INSERT INTO `roomtype` (`RoomTypeID`, `Name`, `Description`, `BasePrice`) VALUES
(1, 'Economy', 'Small room for low budget stays', 35.00),
(2, 'Standard', 'Single room with city view', 50.00),
(3, 'Superior', 'Double room with balcony', 80.00),
(4, 'Deluxe', 'Large room with sea view', 120.00),
(5, 'Suite', 'Luxury suite with jacuzzi and living area', 250.00);

-- --------------------------------------------------------

--
-- Table structure for table `service`
--

CREATE TABLE `service` (
  `ServiceID` int(11) NOT NULL,
  `Name` varchar(100) NOT NULL,
  `Price` decimal(10,2) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `service`
--

INSERT INTO `service` (`ServiceID`, `Name`, `Price`) VALUES
(1, 'Breakfast', 10.00),
(2, 'Romantic Dinner', 60.00),
(3, 'Spa & Massage', 45.00),
(4, 'Laundry', 15.00),
(5, 'Airport Transfer', 25.00),
(6, 'Minibar', 20.00);

-- --------------------------------------------------------

--
-- Table structure for table `staff`
--

CREATE TABLE `staff` (
  `StaffID` int(11) NOT NULL,
  `FirstName` varchar(100) NOT NULL,
  `LastName` varchar(100) NOT NULL,
  `Role` varchar(50) NOT NULL,
  `HireDate` datetime DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `staff`
--

INSERT INTO `staff` (`StaffID`, `FirstName`, `LastName`, `Role`, `HireDate`) VALUES
(1, 'Arben', 'Hoxha', 'Receptionist', '2025-12-17 19:07:50'),
(2, 'Teuta', 'Basha', 'Housekeeper', '2025-12-17 19:07:50'),
(3, 'Genci', 'Kola', 'Manager', '2025-12-17 19:07:50'),
(4, 'Linda', 'Prifti', 'Housekeeper', '2025-12-17 19:07:50'),
(5, 'Sokol', 'Mema', 'Room Service', '2025-12-17 19:07:50'),
(6, 'Ana', 'Lika', 'Receptionist', '2025-12-17 19:07:50');

-- --------------------------------------------------------

--
-- Stand-in structure for view `vw_available_rooms_today`
-- (See below for the actual view)
--
CREATE TABLE `vw_available_rooms_today` (
`RoomNumber` varchar(10)
,`RoomType` varchar(50)
,`BasePrice` decimal(10,2)
,`Floor` int(11)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `vw_client_history`
-- (See below for the actual view)
--
CREATE TABLE `vw_client_history` (
`ClientID` int(11)
,`FirstName` varchar(100)
,`LastName` varchar(100)
,`ReservationID` int(11)
,`RoomNumber` varchar(10)
,`CheckInDate` date
,`CheckOutDate` date
,`Status` varchar(20)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `vw_daily_notifications`
-- (See below for the actual view)
--
CREATE TABLE `vw_daily_notifications` (
`NotificationType` varchar(18)
,`ReservationID` int(11)
,`Client` varchar(201)
,`RoomNumber` varchar(10)
,`Date` date
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `vw_reservation_details`
-- (See below for the actual view)
--
CREATE TABLE `vw_reservation_details` (
`ReservationID` int(11)
,`Client` varchar(201)
,`RoomNumber` varchar(10)
,`RoomType` varchar(50)
,`CheckInDate` date
,`CheckOutDate` date
,`Status` varchar(20)
,`TotalPrice` decimal(10,2)
,`Discount` decimal(5,2)
,`SpecialRequests` text
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `vw_room_occupancy`
-- (See below for the actual view)
--
CREATE TABLE `vw_room_occupancy` (
`RoomType` varchar(50)
,`TotalRooms` bigint(21)
,`OccupiedRooms` decimal(22,0)
,`OccupancyPercentage` decimal(29,4)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `vw_room_revenue_report`
-- (See below for the actual view)
--
CREATE TABLE `vw_room_revenue_report` (
`Year` int(4)
,`Month` int(2)
,`RoomType` varchar(50)
,`TotalRevenue` decimal(32,2)
,`NumberOfReservations` bigint(21)
);

-- --------------------------------------------------------

--
-- Structure for view `vw_available_rooms_today`
--
DROP TABLE IF EXISTS `vw_available_rooms_today`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_available_rooms_today`  AS SELECT `rm`.`RoomNumber` AS `RoomNumber`, `rt`.`Name` AS `RoomType`, `rt`.`BasePrice` AS `BasePrice`, `rm`.`Floor` AS `Floor` FROM (`room` `rm` join `roomtype` `rt` on(`rm`.`RoomTypeID` = `rt`.`RoomTypeID`)) WHERE `rm`.`Status` = 'Available' ;

-- --------------------------------------------------------

--
-- Structure for view `vw_client_history`
--
DROP TABLE IF EXISTS `vw_client_history`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_client_history`  AS SELECT `c`.`ClientID` AS `ClientID`, `c`.`FirstName` AS `FirstName`, `c`.`LastName` AS `LastName`, `r`.`ReservationID` AS `ReservationID`, `rm`.`RoomNumber` AS `RoomNumber`, `r`.`CheckInDate` AS `CheckInDate`, `r`.`CheckOutDate` AS `CheckOutDate`, `r`.`Status` AS `Status` FROM ((`client` `c` join `reservation` `r` on(`c`.`ClientID` = `r`.`ClientID`)) join `room` `rm` on(`r`.`RoomID` = `rm`.`RoomID`)) ;

-- --------------------------------------------------------

--
-- Structure for view `vw_daily_notifications`
--
DROP TABLE IF EXISTS `vw_daily_notifications`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_daily_notifications`  AS SELECT 'Check-In Tomorrow' AS `NotificationType`, `r`.`ReservationID` AS `ReservationID`, concat(`c`.`FirstName`,' ',`c`.`LastName`) AS `Client`, `rm`.`RoomNumber` AS `RoomNumber`, `r`.`CheckInDate` AS `Date` FROM ((`reservation` `r` join `client` `c` on(`r`.`ClientID` = `c`.`ClientID`)) join `room` `rm` on(`r`.`RoomID` = `rm`.`RoomID`)) WHERE `r`.`CheckInDate` = curdate() + interval 1 day AND `r`.`Status` = 'Active'union all select 'Check-Out Tomorrow' AS `NotificationType`,`r`.`ReservationID` AS `ReservationID`,concat(`c`.`FirstName`,' ',`c`.`LastName`) AS `Client`,`rm`.`RoomNumber` AS `RoomNumber`,`r`.`CheckOutDate` AS `Date` from ((`reservation` `r` join `client` `c` on(`r`.`ClientID` = `c`.`ClientID`)) join `room` `rm` on(`r`.`RoomID` = `rm`.`RoomID`)) where `r`.`CheckOutDate` = curdate() + interval 1 day and `r`.`Status` = 'Active'  ;

-- --------------------------------------------------------

--
-- Structure for view `vw_reservation_details`
--
DROP TABLE IF EXISTS `vw_reservation_details`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_reservation_details`  AS SELECT `r`.`ReservationID` AS `ReservationID`, concat(`c`.`FirstName`,' ',`c`.`LastName`) AS `Client`, `rm`.`RoomNumber` AS `RoomNumber`, `rt`.`Name` AS `RoomType`, `r`.`CheckInDate` AS `CheckInDate`, `r`.`CheckOutDate` AS `CheckOutDate`, `r`.`Status` AS `Status`, `r`.`TotalPrice` AS `TotalPrice`, `r`.`Discount` AS `Discount`, `r`.`SpecialRequests` AS `SpecialRequests` FROM (((`reservation` `r` join `client` `c` on(`r`.`ClientID` = `c`.`ClientID`)) join `room` `rm` on(`r`.`RoomID` = `rm`.`RoomID`)) join `roomtype` `rt` on(`rm`.`RoomTypeID` = `rt`.`RoomTypeID`)) ;

-- --------------------------------------------------------

--
-- Structure for view `vw_room_occupancy`
--
DROP TABLE IF EXISTS `vw_room_occupancy`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_room_occupancy`  AS SELECT `rt`.`Name` AS `RoomType`, count(`rm`.`RoomID`) AS `TotalRooms`, sum(case when `rm`.`Status` = 'Occupied' then 1 else 0 end) AS `OccupiedRooms`, sum(case when `rm`.`Status` = 'Occupied' then 1 else 0 end) / count(`rm`.`RoomID`) * 100 AS `OccupancyPercentage` FROM (`room` `rm` join `roomtype` `rt` on(`rm`.`RoomTypeID` = `rt`.`RoomTypeID`)) GROUP BY `rt`.`Name` ;

-- --------------------------------------------------------

--
-- Structure for view `vw_room_revenue_report`
--
DROP TABLE IF EXISTS `vw_room_revenue_report`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_room_revenue_report`  AS SELECT year(`r`.`CheckOutDate`) AS `Year`, month(`r`.`CheckOutDate`) AS `Month`, `rt`.`Name` AS `RoomType`, sum(`r`.`TotalPrice`) AS `TotalRevenue`, count(`r`.`ReservationID`) AS `NumberOfReservations` FROM ((`reservation` `r` join `room` `rm` on(`r`.`RoomID` = `rm`.`RoomID`)) join `roomtype` `rt` on(`rm`.`RoomTypeID` = `rt`.`RoomTypeID`)) WHERE `r`.`Status` = 'Completed' GROUP BY year(`r`.`CheckOutDate`), month(`r`.`CheckOutDate`), `rt`.`Name` ;

--
-- Indexes for dumped tables
--

--
-- Indexes for table `cleaningschedule`
--
ALTER TABLE `cleaningschedule`
  ADD PRIMARY KEY (`CleaningID`),
  ADD KEY `RoomID` (`RoomID`),
  ADD KEY `StaffID` (`StaffID`);

--
-- Indexes for table `client`
--
ALTER TABLE `client`
  ADD PRIMARY KEY (`ClientID`),
  ADD UNIQUE KEY `Email` (`Email`);

--
-- Indexes for table `payment`
--
ALTER TABLE `payment`
  ADD PRIMARY KEY (`PaymentID`),
  ADD KEY `IX_Payment_ReservationID` (`ReservationID`);

--
-- Indexes for table `reservation`
--
ALTER TABLE `reservation`
  ADD PRIMARY KEY (`ReservationID`),
  ADD KEY `RoomID` (`RoomID`),
  ADD KEY `IX_Reservation_ClientID` (`ClientID`),
  ADD KEY `IX_Reservation_Dates` (`CheckInDate`,`CheckOutDate`);

--
-- Indexes for table `reservationservice`
--
ALTER TABLE `reservationservice`
  ADD PRIMARY KEY (`ReservationServiceID`),
  ADD KEY `ServiceID` (`ServiceID`),
  ADD KEY `IX_ReservationService_ReservationID` (`ReservationID`);

--
-- Indexes for table `review`
--
ALTER TABLE `review`
  ADD PRIMARY KEY (`ReviewID`),
  ADD KEY `ReservationID` (`ReservationID`);

--
-- Indexes for table `room`
--
ALTER TABLE `room`
  ADD PRIMARY KEY (`RoomID`),
  ADD UNIQUE KEY `RoomNumber` (`RoomNumber`),
  ADD KEY `RoomTypeID` (`RoomTypeID`),
  ADD KEY `IX_Room_Status` (`Status`);

--
-- Indexes for table `roommaintenance`
--
ALTER TABLE `roommaintenance`
  ADD PRIMARY KEY (`MaintenanceID`),
  ADD KEY `RoomID` (`RoomID`);

--
-- Indexes for table `roomtype`
--
ALTER TABLE `roomtype`
  ADD PRIMARY KEY (`RoomTypeID`),
  ADD UNIQUE KEY `Name` (`Name`);

--
-- Indexes for table `service`
--
ALTER TABLE `service`
  ADD PRIMARY KEY (`ServiceID`);

--
-- Indexes for table `staff`
--
ALTER TABLE `staff`
  ADD PRIMARY KEY (`StaffID`);

--
-- AUTO_INCREMENT for dumped tables
--

--
-- AUTO_INCREMENT for table `cleaningschedule`
--
ALTER TABLE `cleaningschedule`
  MODIFY `CleaningID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT for table `client`
--
ALTER TABLE `client`
  MODIFY `ClientID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- AUTO_INCREMENT for table `payment`
--
ALTER TABLE `payment`
  MODIFY `PaymentID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=5;

--
-- AUTO_INCREMENT for table `reservation`
--
ALTER TABLE `reservation`
  MODIFY `ReservationID` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `reservationservice`
--
ALTER TABLE `reservationservice`
  MODIFY `ReservationServiceID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

--
-- AUTO_INCREMENT for table `review`
--
ALTER TABLE `review`
  MODIFY `ReviewID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT for table `room`
--
ALTER TABLE `room`
  MODIFY `RoomID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=12;

--
-- AUTO_INCREMENT for table `roommaintenance`
--
ALTER TABLE `roommaintenance`
  MODIFY `MaintenanceID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=3;

--
-- AUTO_INCREMENT for table `roomtype`
--
ALTER TABLE `roomtype`
  MODIFY `RoomTypeID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

--
-- AUTO_INCREMENT for table `service`
--
ALTER TABLE `service`
  MODIFY `ServiceID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- AUTO_INCREMENT for table `staff`
--
ALTER TABLE `staff`
  MODIFY `StaffID` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- Constraints for dumped tables
--

--
-- Constraints for table `cleaningschedule`
--
ALTER TABLE `cleaningschedule`
  ADD CONSTRAINT `cleaningschedule_ibfk_1` FOREIGN KEY (`RoomID`) REFERENCES `room` (`RoomID`),
  ADD CONSTRAINT `cleaningschedule_ibfk_2` FOREIGN KEY (`StaffID`) REFERENCES `staff` (`StaffID`);

--
-- Constraints for table `payment`
--
ALTER TABLE `payment`
  ADD CONSTRAINT `payment_ibfk_1` FOREIGN KEY (`ReservationID`) REFERENCES `reservation` (`ReservationID`);

--
-- Constraints for table `reservation`
--
ALTER TABLE `reservation`
  ADD CONSTRAINT `reservation_ibfk_1` FOREIGN KEY (`ClientID`) REFERENCES `client` (`ClientID`),
  ADD CONSTRAINT `reservation_ibfk_2` FOREIGN KEY (`RoomID`) REFERENCES `room` (`RoomID`);

--
-- Constraints for table `reservationservice`
--
ALTER TABLE `reservationservice`
  ADD CONSTRAINT `reservationservice_ibfk_1` FOREIGN KEY (`ReservationID`) REFERENCES `reservation` (`ReservationID`),
  ADD CONSTRAINT `reservationservice_ibfk_2` FOREIGN KEY (`ServiceID`) REFERENCES `service` (`ServiceID`);

--
-- Constraints for table `review`
--
ALTER TABLE `review`
  ADD CONSTRAINT `review_ibfk_1` FOREIGN KEY (`ReservationID`) REFERENCES `reservation` (`ReservationID`);

--
-- Constraints for table `room`
--
ALTER TABLE `room`
  ADD CONSTRAINT `room_ibfk_1` FOREIGN KEY (`RoomTypeID`) REFERENCES `roomtype` (`RoomTypeID`);

--
-- Constraints for table `roommaintenance`
--
ALTER TABLE `roommaintenance`
  ADD CONSTRAINT `roommaintenance_ibfk_1` FOREIGN KEY (`RoomID`) REFERENCES `room` (`RoomID`);
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
