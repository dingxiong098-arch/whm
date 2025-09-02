-- phpMyAdmin SQL Dump
-- version 5.2.2
-- https://www.phpmyadmin.net/
--
-- Host: localhost:3306
-- Generation Time: Sep 02, 2025 at 04:45 AM
-- Server version: 10.11.13-MariaDB-cll-lve
-- PHP Version: 8.4.10

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Database: `warehous_db`
--

DELIMITER $$
--
-- Procedures
--
CREATE DEFINER=`warehous`@`localhost` PROCEDURE `process_pending_order` (IN `p_order_id` BIGINT, IN `p_user_id` INT)   BEGIN
    DECLARE v_type VARCHAR(20);
    DECLARE v_warehouse_id INT;
    DECLARE v_sku VARCHAR(100);
    DECLARE v_quantity DECIMAL(18,4);
    DECLARE v_uom VARCHAR(20);
    DECLARE v_status VARCHAR(20);
    
    -- Get order details
    SELECT type, warehouse_id, sku, quantity, uom, status
    INTO v_type, v_warehouse_id, v_sku, v_quantity, v_uom, v_status
    FROM transactions
    WHERE id = p_order_id;
    
    -- Check if order exists and is pending
    IF v_status = 'pending' THEN
        -- Start transaction
        START TRANSACTION;
        
        -- Update transaction status
        UPDATE transactions 
        SET status = 'completed', 
            user_id = p_user_id
        WHERE id = p_order_id;
        
        -- Update inventory based on transaction type
        IF v_type = 'inbound' THEN
            -- Add to inventory
            INSERT INTO inventory (warehouse_id, sku, lot_no, quantity, uom, status)
            SELECT warehouse_id, sku, lot_no, quantity, uom, 'available'
            FROM transactions
            WHERE id = p_order_id
            ON DUPLICATE KEY UPDATE
            quantity = quantity + VALUES(quantity);
            
        ELSEIF v_type IN ('outbound', 'disposal', 'sale') THEN
            -- Deduct from inventory
            UPDATE inventory 
            SET quantity = quantity - v_quantity
            WHERE warehouse_id = v_warehouse_id 
              AND sku = v_sku 
              AND uom = v_uom
              AND quantity >= v_quantity
            LIMIT 1;
            
            -- Check if update was successful
            IF ROW_COUNT() = 0 THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' 
                SET MESSAGE_TEXT = 'Insufficient inventory for outbound transaction';
            END IF;
        END IF;
        
        COMMIT;
        SELECT 'Order processed successfully' AS message;
    ELSE
        SELECT 'Order is not in pending status' AS message;
    END IF;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `audit_log`
--

CREATE TABLE `audit_log` (
  `id` bigint(20) NOT NULL,
  `transaction_id` bigint(20) DEFAULT NULL,
  `user_id` int(11) DEFAULT NULL,
  `action` varchar(100) DEFAULT NULL,
  `table_name` varchar(50) DEFAULT NULL,
  `record_id` bigint(20) DEFAULT NULL,
  `before_data` longtext DEFAULT NULL,
  `after_data` longtext DEFAULT NULL,
  `ip_address` varchar(45) DEFAULT NULL,
  `user_agent` varchar(255) DEFAULT NULL,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `audit_log`
--

INSERT INTO `audit_log` (`id`, `transaction_id`, `user_id`, `action`, `table_name`, `record_id`, `before_data`, `after_data`, `ip_address`, `user_agent`, `created_at`) VALUES
(1, 1, 1, 'DELETE', 'transactions', 1, '{\"id\": 1, \"type\": \"adjustment\", \"reference_no\": null, \"warehouse_id\": 1, \"sku\": \"asf\", \"lot_no\": \"asf\", \"quantity\": 15.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": null}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(2, 2, 1, 'DELETE', 'transactions', 2, '{\"id\": 2, \"type\": \"adjustment\", \"reference_no\": \"\", \"warehouse_id\": 1, \"sku\": \"10\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": null, \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(3, 3, 1, 'DELETE', 'transactions', 3, '{\"id\": 3, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 1, \"sku\": \"asg\", \"lot_no\": \"10\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(4, 4, 1, 'DELETE', 'transactions', 4, '{\"id\": 4, \"type\": \"adjustment\", \"reference_no\": \"MANUAL-1756646809516\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1000.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Manual stock addition\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(5, 5, 1, 'DELETE', 'transactions', 5, '{\"id\": 5, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 1, \"sku\": \"asg\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(6, 6, 1, 'DELETE', 'transactions', 6, '{\"id\": 6, \"type\": \"outbound\", \"reference_no\": \"10\", \"warehouse_id\": 1, \"sku\": \"asg\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH1-10-10-10-Ground\", \"to_location\": null, \"notes\": \"Customer: 10,  | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH1-10-10-10-Ground\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(7, 7, 1, 'DELETE', 'transactions', 7, '{\"id\": 7, \"type\": \"inbound\", \"reference_no\": \"20\", \"warehouse_id\": 2, \"sku\": \"Ware2\", \"lot_no\": \"20\", \"quantity\": 20.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": \"WH2-20-20-20-20\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(8, 8, 1, 'DELETE', 'transactions', 8, '{\"id\": 8, \"type\": \"outbound\", \"reference_no\": \"20\", \"warehouse_id\": 2, \"sku\": \"Ware2\", \"lot_no\": \"20\", \"quantity\": 10.0000, \"uom\": \"BOX\", \"from_location\": \"WH2-20-20-20-20\", \"to_location\": null, \"notes\": \"Customer: 20,  | Deductions: [{\\\"lot_no\\\":\\\"20\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH2-20-20-20-20\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(9, 9, 1, 'DELETE', 'transactions', 9, '{\"id\": 9, \"type\": \"outbound\", \"reference_no\": \"wwwii12\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Customer: nmmm,  | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(10, 10, 1, 'DELETE', 'transactions', 10, '{\"id\": 10, \"type\": \"inbound\", \"reference_no\": \"4549\", \"warehouse_id\": 1, \"sku\": \"Ware2\", \"lot_no\": \"kl567890\", \"quantity\": 1.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(11, 11, 1, 'DELETE', 'transactions', 11, '{\"id\": 11, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 2, \"sku\": \"Ware2\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": \"WH2-20-20-20-20\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(12, 12, 1, 'DELETE', 'transactions', 12, '{\"id\": 12, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"Ware2\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(13, 13, 1, 'DELETE', 'transactions', 13, '{\"id\": 13, \"type\": \"outbound\", \"reference_no\": \"TRF-1756655527380\", \"warehouse_id\": 3, \"sku\": \"Ware2\", \"lot_no\": \"10\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Transfer to Warehouse 1.  | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":1,\\\"location\\\":\\\"WH3-10-10-10-10\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(14, 14, 1, 'DELETE', 'transactions', 14, '{\"id\": 14, \"type\": \"inbound\", \"reference_no\": \"TRF-1756655527661\", \"warehouse_id\": 1, \"sku\": \"Ware2\", \"lot_no\": \"10\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Transfer from Warehouse 3. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(15, 15, 1, 'DELETE', 'transactions', 15, '{\"id\": 15, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"Ware3\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(16, 16, 1, 'DELETE', 'transactions', 16, '{\"id\": 16, \"type\": \"outbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"Ware3\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: 00,  | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH3-10-10-10-10\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(17, 17, 1, 'DELETE', 'transactions', 17, '{\"id\": 17, \"type\": \"inbound\", \"reference_no\": \"Po3333\", \"warehouse_id\": 3, \"sku\": \"920087\", \"lot_no\": \"w344\", \"quantity\": 1000.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(18, 18, 1, 'DELETE', 'transactions', 18, '{\"id\": 18, \"type\": \"outbound\", \"reference_no\": \"TRF-1756656138388\", \"warehouse_id\": 3, \"sku\": \"920087\", \"lot_no\": \"w344\", \"quantity\": 500.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Transfer to Warehouse 1.  | Deductions: [{\\\"lot_no\\\":\\\"w344\\\",\\\"quantity\\\":500,\\\"location\\\":\\\"WH3-10-10-10-10\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(19, 19, 1, 'DELETE', 'transactions', 19, '{\"id\": 19, \"type\": \"inbound\", \"reference_no\": \"TRF-1756656138745\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"w344\", \"quantity\": 500.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Transfer from Warehouse 3. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(20, 20, 1, 'DELETE', 'transactions', 20, '{\"id\": 20, \"type\": \"outbound\", \"reference_no\": \"10\", \"warehouse_id\": 1, \"sku\": \"Ware2\", \"lot_no\": \"10\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Customer: Kk,  | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(21, 21, 1, 'DELETE', 'transactions', 21, '{\"id\": 21, \"type\": \"outbound\", \"reference_no\": \"10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \" | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(22, 22, 1, 'DELETE', 'transactions', 22, '{\"id\": 22, \"type\": \"outbound\", \"reference_no\": \"SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(23, 23, 1, 'DELETE', 'transactions', 23, '{\"id\": 23, \"type\": \"outbound\", \"reference_no\": \"SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(24, 24, 1, 'DELETE', 'transactions', 24, '{\"id\": 24, \"type\": \"inbound\", \"reference_no\": \"20\", \"warehouse_id\": 1, \"sku\": \"SKU000001\", \"lot_no\": \"10\", \"quantity\": 1.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(25, 25, 1, 'DELETE', 'transactions', 25, '{\"id\": 25, \"type\": \"outbound\", \"reference_no\": \"SO-SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(26, 26, 1, 'DELETE', 'transactions', 26, '{\"id\": 26, \"type\": \"outbound\", \"reference_no\": \"SO-SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(27, 27, 1, 'DELETE', 'transactions', 27, '{\"id\": 27, \"type\": \"outbound\", \"reference_no\": \"SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(28, 28, 1, 'DELETE', 'transactions', 28, '{\"id\": 28, \"type\": \"outbound\", \"reference_no\": \"SO-SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(29, 29, 1, 'DELETE', 'transactions', 29, '{\"id\": 29, \"type\": \"outbound\", \"reference_no\": \"SO-SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(30, 30, 1, 'DELETE', 'transactions', 30, '{\"id\": 30, \"type\": \"outbound\", \"reference_no\": \"SO-10\", \"warehouse_id\": 1, \"sku\": \"920087\", \"lot_no\": \"LOT-250831\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Batch processed shipment to Unknown Customer | Deductions: [{\\\"lot_no\\\":\\\"LOT-250831\\\",\\\"quantity\\\":1,\\\"location\\\":null}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(31, 31, 1, 'DELETE', 'transactions', 31, '{\"id\": 31, \"type\": \"inbound\", \"reference_no\": \")฿฿\", \"warehouse_id\": 1, \"sku\": \"SKU000001\", \"lot_no\": \"00\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(32, 32, 1, 'DELETE', 'transactions', 32, '{\"id\": 32, \"type\": \"inbound\", \"reference_no\": \"Nn\", \"warehouse_id\": 1, \"sku\": \"SKU000001\", \"lot_no\": \"Oo\", \"quantity\": 99.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-A-Zone A-WH1-1\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(33, 33, 1, 'DELETE', 'transactions', 33, '{\"id\": 33, \"type\": \"inbound\", \"reference_no\": \"Oo\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": \"Test\", \"quantity\": 1.0000, \"uom\": \"1\", \"from_location\": null, \"to_location\": \"WH1-A-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(34, 34, 1, 'DELETE', 'transactions', 34, '{\"id\": 34, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": \"K\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-A-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(35, 35, 1, 'DELETE', 'transactions', 35, '{\"id\": 35, \"type\": \"inbound\", \"reference_no\": \"Kk\", \"warehouse_id\": 1, \"sku\": \"Box Parlet\", \"lot_no\": \"Kk\", \"quantity\": 10.0000, \"uom\": \"1\", \"from_location\": null, \"to_location\": \"WH1-A-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(36, 36, 1, 'DELETE', 'transactions', 36, '{\"id\": 36, \"type\": \"inbound\", \"reference_no\": \"Kk\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": \"Kk\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-A-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(37, 37, 1, 'DELETE', 'transactions', 37, '{\"id\": 37, \"type\": \"adjustment\", \"reference_no\": \"K\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": null, \"quantity\": 0.0000, \"uom\": \"1\", \"from_location\": null, \"to_location\": null, \"notes\": \"Cancelled pending shipment for K\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(38, 38, 1, 'DELETE', 'transactions', 38, '{\"id\": 38, \"type\": \"adjustment\", \"reference_no\": \"J\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": null, \"quantity\": 0.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Cancelled pending shipment for J\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(39, 39, 1, 'DELETE', 'transactions', 39, '{\"id\": 39, \"type\": \"adjustment\", \"reference_no\": \"kk\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": null, \"quantity\": 0.0000, \"uom\": \"1\", \"from_location\": null, \"to_location\": null, \"notes\": \"Cancelled pending shipment for k\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(40, 40, 1, 'DELETE', 'transactions', 40, '{\"id\": 40, \"type\": \"outbound\", \"reference_no\": \"Nn\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": \"Test\", \"quantity\": 12.0000, \"uom\": \"PCS\", \"from_location\": \"WH1-A-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Kk | Deductions: [{\\\"lot_no\\\":\\\"Test\\\",\\\"quantity\\\":0.025000000000000001387778780781445675529539585113525390625,\\\"location\\\":\\\"WH1-A-10-10-10\\\",\\\"uom\\\":\\\"1\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(41, 41, 1, 'DELETE', 'transactions', 41, '{\"id\": 41, \"type\": \"inbound\", \"reference_no\": \"Jj\", \"warehouse_id\": 1, \"sku\": \"Box Parlet\", \"lot_no\": \"Kk\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(42, 42, 1, 'DELETE', 'transactions', 42, '{\"id\": 42, \"type\": \"outbound\", \"reference_no\": \"N\", \"warehouse_id\": 1, \"sku\": \"Box Parlet\", \"lot_no\": \"Kk\", \"quantity\": 1209.0000, \"uom\": \"PCS\", \"from_location\": \"WH1-A-10-10-10\", \"to_location\": null, \"notes\": \"Customer: K | Deductions: [{\\\"lot_no\\\":\\\"Kk\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH1-A-10-10-10\\\",\\\"uom\\\":\\\"1\\\"},{\\\"lot_no\\\":\\\"Kk\\\",\\\"quantity\\\":9,\\\"location\\\":\\\"WH1-10-10-10-Ground\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(43, 43, 1, 'DELETE', 'transactions', 43, '{\"id\": 43, \"type\": \"inbound\", \"reference_no\": \"I\", \"warehouse_id\": 1, \"sku\": \"100pcsbox\", \"lot_no\": \"J\", \"quantity\": 9.0000, \"uom\": \"BOZ\", \"from_location\": null, \"to_location\": \"WH1-A-Zone A-WH1-1\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(44, 44, 1, 'DELETE', 'transactions', 44, '{\"id\": 44, \"type\": \"outbound\", \"reference_no\": \"J\", \"warehouse_id\": 1, \"sku\": \"100pcsbox\", \"lot_no\": \"J\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH1-A-Zone A-WH1-1\", \"to_location\": null, \"notes\": \"Processed shipment to K | Deductions: [{\\\"lot_no\\\":\\\"J\\\",\\\"quantity\\\":0.1000000000000000055511151231257827021181583404541015625,\\\"location\\\":\\\"WH1-A-Zone A-WH1-1\\\",\\\"uom\\\":\\\"BOZ\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(45, 45, 1, 'DELETE', 'transactions', 45, '{\"id\": 45, \"type\": \"outbound\", \"reference_no\": \"M\", \"warehouse_id\": 1, \"sku\": \"Test Pcs Box\", \"lot_no\": \"Test\", \"quantity\": 20.0000, \"uom\": \"PCS\", \"from_location\": \"WH1-A-10-10-10\", \"to_location\": null, \"notes\": \"Processed shipment to I | Deductions: [{\\\"lot_no\\\":\\\"Test\\\",\\\"quantity\\\":0.041666666666666664353702032030923874117434024810791015625,\\\"location\\\":\\\"WH1-A-10-10-10\\\",\\\"uom\\\":\\\"1\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(46, 46, 1, 'DELETE', 'transactions', 46, '{\"id\": 46, \"type\": \"inbound\", \"reference_no\": \"20\", \"warehouse_id\": 2, \"sku\": \"Pcs Box WH2\", \"lot_no\": \"I\", \"quantity\": 20.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": \"WH2-20-20-20-20\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(47, 47, 1, 'DELETE', 'transactions', 47, '{\"id\": 47, \"type\": \"inbound\", \"reference_no\": \"J\", \"warehouse_id\": 2, \"sku\": \"Ware2\", \"lot_no\": \"K\", \"quantity\": 20.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH2-20-20-20-20\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(48, 48, 1, 'DELETE', 'transactions', 48, '{\"id\": 48, \"type\": \"inbound\", \"reference_no\": \"Jj\", \"warehouse_id\": 2, \"sku\": \"Pcs Box WH2\", \"lot_no\": \"Jj\", \"quantity\": 66.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH2-20-20-20-20\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(49, 49, 1, 'DELETE', 'transactions', 49, '{\"id\": 49, \"type\": \"outbound\", \"reference_no\": \"Kk\", \"warehouse_id\": 2, \"sku\": \"Pcs Box WH2\", \"lot_no\": \"I\", \"quantity\": 4066.0000, \"uom\": \"PCS\", \"from_location\": \"WH2-20-20-20-20\", \"to_location\": null, \"notes\": \"Processed shipment to Kk | Deductions: [{\\\"lot_no\\\":\\\"I\\\",\\\"quantity\\\":20,\\\"location\\\":\\\"WH2-20-20-20-20\\\",\\\"uom\\\":\\\"BOX\\\"},{\\\"lot_no\\\":\\\"Jj\\\",\\\"quantity\\\":66,\\\"location\\\":\\\"WH2-20-20-20-20\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(50, 50, 1, 'DELETE', 'transactions', 50, '{\"id\": 50, \"type\": \"adjustment\", \"reference_no\": \"Jj\", \"warehouse_id\": 2, \"sku\": \"Ware2\", \"lot_no\": null, \"quantity\": 0.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Cancelled pending shipment for K\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(51, 51, 1, 'DELETE', 'transactions', 51, '{\"id\": 51, \"type\": \"inbound\", \"reference_no\": \"ว\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"ว\", \"quantity\": 10.0000, \"uom\": \"BOX\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(52, 52, 1, 'DELETE', 'transactions', 52, '{\"id\": 52, \"type\": \"inbound\", \"reference_no\": \"K\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"K\", \"quantity\": 100.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(53, 53, 1, 'DELETE', 'transactions', 53, '{\"id\": 53, \"type\": \"outbound\", \"reference_no\": \"K\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"ว\", \"quantity\": 10.0000, \"uom\": \"BOX\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Processed shipment to K | Deductions: [{\\\"lot_no\\\":\\\"\\\\u0e27\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"BOX\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(54, 54, 1, 'DELETE', 'transactions', 54, '{\"id\": 54, \"type\": \"outbound\", \"reference_no\": \"TRF-1756707950052\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"K\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Processed shipment to Warehouse 4 | Deductions: [{\\\"lot_no\\\":\\\"K\\\",\\\"quantity\\\":\\\"10.0000\\\",\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(55, 55, 1, 'DELETE', 'transactions', 55, '{\"id\": 55, \"type\": \"inbound\", \"reference_no\": \"NG-IN-1756710380422\", \"warehouse_id\": 4, \"sku\": \"NG-ALUM-001\", \"lot_no\": \"K\", \"quantity\": 1.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Defect: Surface Defect. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(56, 56, 1, 'DELETE', 'transactions', 56, '{\"id\": 56, \"type\": \"inbound\", \"reference_no\": \"NG-IN-1756710471962\", \"warehouse_id\": 4, \"sku\": \"NG-STEEL-001\", \"lot_no\": \"Jj\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Defect: Color Variation. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(57, 57, 1, 'DELETE', 'transactions', 57, '{\"id\": 57, \"type\": \"inbound\", \"reference_no\": \"NG-IN-1756710625649\", \"warehouse_id\": 4, \"sku\": \"NG-ALUM-001\", \"lot_no\": \"\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Defect: Dimension Error. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(58, 58, 1, 'DELETE', 'transactions', 58, '{\"id\": 58, \"type\": \"transfer\", \"reference_no\": \"TRANSFER-1756710726970\", \"warehouse_id\": 4, \"sku\": \"NG-ALUM-001\", \"lot_no\": \"\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"disposal\", \"notes\": \"Kk\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(59, 59, 1, 'DELETE', 'transactions', 59, '{\"id\": 59, \"type\": \"inbound\", \"reference_no\": \"SCRAP-IN-1756716975974\", \"warehouse_id\": 4, \"sku\": \"SCRAP-STEEL\", \"lot_no\": \"LOT-1756716975974\", \"quantity\": 20.0000, \"uom\": \"KG\", \"from_location\": null, \"to_location\": \"WH4-SCALE-STATION\", \"notes\": \"Scrap material collection\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(60, 60, 1, 'DELETE', 'transactions', 60, '{\"id\": 60, \"type\": \"disposal\", \"reference_no\": \"DISPOSE-1756717004940\", \"warehouse_id\": 4, \"sku\": \"NG-ALUM-001\", \"lot_no\": \"K\", \"quantity\": 20.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"disposal\", \"notes\": \"Nn\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(61, 61, 1, 'DELETE', 'transactions', 61, '{\"id\": 61, \"type\": \"inbound\", \"reference_no\": \"SCRAP-IN-1756717107380\", \"warehouse_id\": 4, \"sku\": \"SCRAP-COPPER\", \"lot_no\": \"LOT-1756717107380\", \"quantity\": 20.0000, \"uom\": \"KG\", \"from_location\": null, \"to_location\": \"WH4-SCALE-STATION\", \"notes\": \"Scrap material collection\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(62, 62, 1, 'DELETE', 'transactions', 62, '{\"id\": 62, \"type\": \"sale\", \"reference_no\": \"SALE-1756717113992\", \"warehouse_id\": 4, \"sku\": \"SCRAP-COPPER\", \"lot_no\": \"LOT-1756717107380\", \"quantity\": 10.0000, \"uom\": \"KG\", \"from_location\": \"WH4-SCALE-STATION\", \"to_location\": null, \"notes\": \"Buyer: , Price: /kg, Total: , Buyer: Jj, Price: ¥10/kg, Total: ¥100, Invoice: , Weighing: \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(63, 63, 1, 'DELETE', 'transactions', 63, '{\"id\": 63, \"type\": \"inbound\", \"reference_no\": \"SCRAP-IN-1756717261978\", \"warehouse_id\": 4, \"sku\": \"SCRAP-COPPER\", \"lot_no\": \"LOT-1756717261978\", \"quantity\": 20.0000, \"uom\": \"KG\", \"from_location\": null, \"to_location\": \"WH4-SCRAP-ALUM-01\", \"notes\": \"Scrap material collection\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(64, 64, 1, 'DELETE', 'transactions', 64, '{\"id\": 64, \"type\": \"sale\", \"reference_no\": \"WEIGH-1756717282782\", \"warehouse_id\": 4, \"sku\": \"SCRAP-COPPER\", \"lot_no\": \"LOT-1756717107380\", \"quantity\": 2.0000, \"uom\": \"KG\", \"from_location\": \"WH4-SCALE-STATION\", \"to_location\": null, \"notes\": \"Buyer: , Price: /kg, Total: , Vendor: , Gross: 20kg, Tare: 18kg\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(65, 65, 1, 'DELETE', 'transactions', 65, '{\"id\": 65, \"type\": \"inbound\", \"reference_no\": \"SCRAP-IN-1756717343005\", \"warehouse_id\": 4, \"sku\": \"SCRAP-COPPER\", \"lot_no\": \"LOT-1756717343005\", \"quantity\": 100.0000, \"uom\": \"KG\", \"from_location\": null, \"to_location\": \"WH4-SCALE-STATION\", \"notes\": \"Scrap material collection\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(66, 66, 1, 'DELETE', 'transactions', 66, '{\"id\": 66, \"type\": \"sale\", \"reference_no\": \"SALE-1756717367523\", \"warehouse_id\": 4, \"sku\": \"SCRAP-COPPER\", \"lot_no\": \"LOT-1756717107380\", \"quantity\": 100.0000, \"uom\": \"KG\", \"from_location\": \"WH4-SCALE-STATION\", \"to_location\": null, \"notes\": \"Buyer: , Price: /kg, Total: , Buyer: ㅏ, Price: ¥25/kg, Total: ¥2500, Invoice: , Weighing: \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(67, 67, 1, 'DELETE', 'transactions', 67, '{\"id\": 67, \"type\": \"outbound\", \"reference_no\": \"TRF-1756723582766\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"K\", \"quantity\": 50.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Customer, Transfer to Warehouse 1.  | Deductions: [{\\\"lot_no\\\":\\\"K\\\",\\\"quantity\\\":50,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(68, 68, 1, 'DELETE', 'transactions', 68, '{\"id\": 68, \"type\": \"outbound\", \"reference_no\": \"TRF-1756723708649\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"K\", \"quantity\": 40.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Customer, Transfer to Warehouse 1.  | Deductions: [{\\\"lot_no\\\":\\\"K\\\",\\\"quantity\\\":40,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(69, 69, 1, 'DELETE', 'transactions', 69, '{\"id\": 69, \"type\": \"outbound\", \"reference_no\": \"TRF-1756723727177\", \"warehouse_id\": 3, \"sku\": \"920087\", \"lot_no\": \"w344\", \"quantity\": 40.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Customer, Transfer to Warehouse 2.  | Deductions: [{\\\"lot_no\\\":\\\"w344\\\",\\\"quantity\\\":40,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(70, 70, 1, 'DELETE', 'transactions', 70, '{\"id\": 70, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(71, 71, 1, 'DELETE', 'transactions', 71, '{\"id\": 71, \"type\": \"outbound\", \"reference_no\": \"TRF-1756723780867\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Customer, Transfer to Warehouse 2. From Location: WH3-10-10-10-10 | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(72, 72, 1, 'DELETE', 'transactions', 72, '{\"id\": 72, \"type\": \"inbound\", \"reference_no\": \"TRF-1756723781228\", \"warehouse_id\": 2, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Transfer from Warehouse 3. From Location: WH3-10-10-10-10\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(73, 73, 1, 'DELETE', 'transactions', 73, '{\"id\": 73, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(74, 74, 1, 'DELETE', 'transactions', 74, '{\"id\": 74, \"type\": \"outbound\", \"reference_no\": \"TRF-1756723798227\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Customer, Transfer to Warehouse 1. From Location: WH3-10-10-10-10 | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(75, 75, 1, 'DELETE', 'transactions', 75, '{\"id\": 75, \"type\": \"inbound\", \"reference_no\": \"TRF-1756723798659\", \"warehouse_id\": 1, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Transfer from Warehouse 3. From Location: WH3-10-10-10-10\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(76, 76, 1, 'DELETE', 'transactions', 76, '{\"id\": 76, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(77, 77, 1, 'DELETE', 'transactions', 77, '{\"id\": 77, \"type\": \"outbound\", \"reference_no\": \"TRF-1756724337034\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": null, \"notes\": \"Customer: Customer, Transfer to Warehouse 1. From Location: WH3-10-10-10-10 | Deductions: [{\\\"lot_no\\\":\\\"10\\\",\\\"quantity\\\":10,\\\"location\\\":\\\"WH3-10-10-10-10\\\",\\\"uom\\\":\\\"PCS\\\"}]\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(78, 78, 1, 'DELETE', 'transactions', 78, '{\"id\": 78, \"type\": \"inbound\", \"reference_no\": \"TRF-1756724337352\", \"warehouse_id\": 1, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": null, \"notes\": \"Transfer from Warehouse 3. From Location: WH3-10-10-10-10\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(79, 79, 1, 'DELETE', 'transactions', 79, '{\"id\": 79, \"type\": \"inbound\", \"reference_no\": \"10\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10100.0000, \"uom\": \"PCS\", \"from_location\": null, \"to_location\": \"WH3-10-10-10-10\", \"notes\": \"\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(80, 80, 1, 'DELETE', 'transactions', 80, '{\"id\": 80, \"type\": \"transfer\", \"reference_no\": \"TRF-1756728129751\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": \"WH1-10-10-10-Ground\", \"notes\": \"Transfer to Warehouse 1. From Location: WH3-10-10-10-10 | Approved: 10\"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(81, 81, 1, 'DELETE', 'transactions', 81, '{\"id\": 81, \"type\": \"transfer\", \"reference_no\": \"TRF-1756728163799\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": \"Warehouse 2\", \"notes\": \"Transfer to Warehouse 2. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42'),
(82, 82, 1, 'DELETE', 'transactions', 82, '{\"id\": 82, \"type\": \"transfer\", \"reference_no\": \"TRF-1756728169608\", \"warehouse_id\": 3, \"sku\": \"WH3 Pcs Box\", \"lot_no\": \"10\", \"quantity\": 10.0000, \"uom\": \"PCS\", \"from_location\": \"WH3-10-10-10-10\", \"to_location\": \"Warehouse 4\", \"notes\": \"Transfer to Warehouse 4. \"}', NULL, NULL, NULL, '2025-09-01 15:09:42');

-- --------------------------------------------------------

--
-- Table structure for table `categories`
--

CREATE TABLE `categories` (
  `id` int(11) NOT NULL,
  `name` varchar(100) NOT NULL,
  `description` text DEFAULT NULL,
  `created_at` timestamp NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=latin1 COLLATE=latin1_swedish_ci;

--
-- Dumping data for table `categories`
--

INSERT INTO `categories` (`id`, `name`, `description`, `created_at`) VALUES
(1, 'Electronics', 'Electronic devices and components', '2025-08-31 14:34:26'),
(2, 'Textiles', 'Fabrics and clothing materials', '2025-08-31 14:34:26'),
(3, 'Furniture', 'Office and home furniture', '2025-08-31 14:34:26'),
(4, 'Raw Materials', 'Unprocessed materials', '2025-08-31 14:34:26'),
(5, 'Packaging', 'Packaging materials and supplies', '2025-08-31 14:34:26'),
(6, 'Tools', 'Equipment and tools', '2025-08-31 14:34:26'),
(7, 'Consumables', 'Consumable supplies', '2025-08-31 14:34:26');

-- --------------------------------------------------------

--
-- Table structure for table `inventory`
--

CREATE TABLE `inventory` (
  `id` bigint(20) NOT NULL,
  `warehouse_id` int(11) NOT NULL,
  `location_id` int(11) DEFAULT NULL,
  `sku` varchar(100) NOT NULL,
  `material_type` varchar(50) DEFAULT NULL,
  `lot_no` varchar(100) NOT NULL DEFAULT '',
  `quantity` decimal(18,4) NOT NULL DEFAULT 0.0000,
  `uom` varchar(20) NOT NULL DEFAULT 'PCS',
  `unit_price` decimal(15,2) DEFAULT NULL,
  `currency` enum('USD','THB','CNY') DEFAULT 'CNY',
  `status` varchar(20) DEFAULT 'available',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `expiry_date` date DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Triggers `inventory`
--
DELIMITER $$
CREATE TRIGGER `prevent_negative_inventory` BEFORE UPDATE ON `inventory` FOR EACH ROW BEGIN
    IF NEW.quantity < 0 THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Cannot have negative inventory quantity';
    END IF;
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `update_location_usage_after_delete` AFTER DELETE ON `inventory` FOR EACH ROW BEGIN
    IF OLD.location_id IS NOT NULL THEN
        UPDATE `locations` 
        SET `used` = (
            SELECT COALESCE(SUM(quantity), 0) 
            FROM `inventory` 
            WHERE location_id = OLD.location_id
        )
        WHERE id = OLD.location_id;
    END IF;
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `update_location_usage_after_insert` AFTER INSERT ON `inventory` FOR EACH ROW BEGIN
    IF NEW.location_id IS NOT NULL THEN
        UPDATE `locations` 
        SET `used` = (
            SELECT COALESCE(SUM(quantity), 0) 
            FROM `inventory` 
            WHERE location_id = NEW.location_id
        )
        WHERE id = NEW.location_id;
    END IF;
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `update_location_usage_after_update` AFTER UPDATE ON `inventory` FOR EACH ROW BEGIN
    IF NEW.location_id IS NOT NULL OR OLD.location_id IS NOT NULL THEN
        -- Update old location if changed
        IF OLD.location_id IS NOT NULL AND OLD.location_id != IFNULL(NEW.location_id, 0) THEN
            UPDATE `locations` 
            SET `used` = (
                SELECT COALESCE(SUM(quantity), 0) 
                FROM `inventory` 
                WHERE location_id = OLD.location_id
            )
            WHERE id = OLD.location_id;
        END IF;
        
        -- Update new location
        IF NEW.location_id IS NOT NULL THEN
            UPDATE `locations` 
            SET `used` = (
                SELECT COALESCE(SUM(quantity), 0) 
                FROM `inventory` 
                WHERE location_id = NEW.location_id
            )
            WHERE id = NEW.location_id;
        END IF;
    END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `items`
--

CREATE TABLE `items` (
  `id` int(11) NOT NULL,
  `sku` varchar(50) NOT NULL,
  `name` varchar(255) NOT NULL,
  `category` varchar(100) DEFAULT NULL,
  `price` decimal(15,2) DEFAULT 0.00,
  `currency` enum('USD','THB','CNY') DEFAULT 'CNY',
  `uom` varchar(20) DEFAULT 'PCS',
  `uom_mapping` text DEFAULT NULL COMMENT 'JSON or text format: {"pcs":1,"box":120,"pallet":12000} or "120 pcs = 1 box"',
  `min_stock` decimal(15,2) DEFAULT 0.00,
  `assigned_warehouses` text DEFAULT NULL,
  `max_stock` decimal(15,2) DEFAULT NULL,
  `status` enum('active','inactive','discontinued') DEFAULT 'active',
  `description` text DEFAULT NULL,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `locations`
--

CREATE TABLE `locations` (
  `id` int(11) NOT NULL,
  `location_code` varchar(50) NOT NULL,
  `warehouse_id` int(11) NOT NULL,
  `zone` varchar(20) DEFAULT NULL,
  `type` varchar(50) DEFAULT NULL,
  `aisle` varchar(20) DEFAULT NULL,
  `rack` varchar(20) DEFAULT NULL,
  `level` varchar(20) DEFAULT NULL,
  `bin` varchar(50) DEFAULT NULL,
  `capacity` decimal(15,2) DEFAULT 0.00,
  `used` decimal(15,2) DEFAULT 0.00,
  `available` decimal(15,2) GENERATED ALWAYS AS (`capacity` - `used`) STORED,
  `status` enum('active','inactive','maintenance') DEFAULT 'active',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
  `code` varchar(50) GENERATED ALWAYS AS (`location_code`) VIRTUAL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `pending_shipments`
--

CREATE TABLE `pending_shipments` (
  `id` bigint(20) NOT NULL,
  `warehouse_id` int(11) NOT NULL,
  `sku` varchar(100) NOT NULL,
  `lot_no` varchar(100) DEFAULT NULL,
  `quantity` decimal(18,4) NOT NULL,
  `uom` varchar(20) NOT NULL DEFAULT 'PCS',
  `reference_no` varchar(100) NOT NULL,
  `customer_name` varchar(255) DEFAULT NULL,
  `priority` enum('low','normal','high','urgent') DEFAULT 'normal',
  `carrier` varchar(100) DEFAULT NULL,
  `tracking_no` varchar(100) DEFAULT NULL,
  `status` enum('pending','processing','shipped','cancelled') DEFAULT 'pending',
  `notes` text DEFAULT NULL,
  `original_quantity` decimal(18,4) DEFAULT NULL,
  `original_uom` varchar(20) DEFAULT NULL,
  `allocation_method` varchar(10) DEFAULT 'FIFO' COMMENT 'FIFO or FEFO allocation method',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

-- --------------------------------------------------------

--
-- Table structure for table `transactions`
--

CREATE TABLE `transactions` (
  `id` bigint(20) NOT NULL,
  `type` enum('inbound','outbound','transfer','adjustment','disposal','sale','rework') NOT NULL,
  `action_type` varchar(50) DEFAULT NULL,
  `reference_no` varchar(100) DEFAULT NULL,
  `warehouse_id` int(11) NOT NULL,
  `from_warehouse_id` int(11) DEFAULT NULL,
  `to_warehouse_id` int(11) DEFAULT NULL,
  `sku` varchar(100) NOT NULL,
  `lot_no` varchar(100) DEFAULT NULL,
  `quantity` decimal(18,4) NOT NULL,
  `price_per_unit` decimal(15,4) DEFAULT NULL,
  `price_per_kg` decimal(15,4) DEFAULT NULL,
  `total_value` decimal(18,2) DEFAULT NULL,
  `uom` varchar(20) NOT NULL DEFAULT 'PCS',
  `from_location` varchar(100) DEFAULT NULL,
  `to_location` varchar(100) DEFAULT NULL,
  `user_id` int(11) DEFAULT NULL,
  `notes` text DEFAULT NULL,
  `defect_type` varchar(100) DEFAULT NULL,
  `status` enum('pending','completed','cancelled','processed','rework') DEFAULT 'completed',
  `transfer_status` enum('pending','approved','rejected','completed') DEFAULT 'pending',
  `original_quantity` decimal(18,4) DEFAULT NULL,
  `original_uom` varchar(20) DEFAULT NULL,
  `customer_name` varchar(255) DEFAULT NULL,
  `buyer` varchar(255) DEFAULT NULL,
  `allocation_method` enum('FIFO','FEFO') DEFAULT NULL,
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Triggers `transactions`
--
DELIMITER $$
CREATE TRIGGER `transactions_audit_delete` AFTER DELETE ON `transactions` FOR EACH ROW BEGIN
    INSERT INTO `audit_log` (
        `transaction_id`,
        `user_id`,
        `action`,
        `table_name`,
        `record_id`,
        `before_data`,
        `created_at`
    ) VALUES (
        OLD.id,
        OLD.user_id,
        'DELETE',
        'transactions',
        OLD.id,
        JSON_OBJECT(
            'id', OLD.id,
            'type', OLD.type,
            'reference_no', OLD.reference_no,
            'warehouse_id', OLD.warehouse_id,
            'sku', OLD.sku,
            'lot_no', OLD.lot_no,
            'quantity', OLD.quantity,
            'uom', OLD.uom,
            'from_location', OLD.from_location,
            'to_location', OLD.to_location,
            'notes', OLD.notes
        ),
        NOW()
    );
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `transactions_audit_insert` AFTER INSERT ON `transactions` FOR EACH ROW BEGIN
    INSERT INTO `audit_log` (
        `transaction_id`,
        `user_id`,
        `action`,
        `table_name`,
        `record_id`,
        `after_data`,
        `created_at`
    ) VALUES (
        NEW.id,
        NEW.user_id,
        'INSERT',
        'transactions',
        NEW.id,
        JSON_OBJECT(
            'id', NEW.id,
            'type', NEW.type,
            'reference_no', NEW.reference_no,
            'warehouse_id', NEW.warehouse_id,
            'sku', NEW.sku,
            'lot_no', NEW.lot_no,
            'quantity', NEW.quantity,
            'uom', NEW.uom,
            'from_location', NEW.from_location,
            'to_location', NEW.to_location,
            'notes', NEW.notes
        ),
        NOW()
    );
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `transactions_audit_update` AFTER UPDATE ON `transactions` FOR EACH ROW BEGIN
    INSERT INTO `audit_log` (
        `transaction_id`,
        `user_id`,
        `action`,
        `table_name`,
        `record_id`,
        `before_data`,
        `after_data`,
        `created_at`
    ) VALUES (
        NEW.id,
        NEW.user_id,
        'UPDATE',
        'transactions',
        NEW.id,
        JSON_OBJECT(
            'id', OLD.id,
            'type', OLD.type,
            'reference_no', OLD.reference_no,
            'warehouse_id', OLD.warehouse_id,
            'sku', OLD.sku,
            'lot_no', OLD.lot_no,
            'quantity', OLD.quantity,
            'uom', OLD.uom,
            'from_location', OLD.from_location,
            'to_location', OLD.to_location,
            'notes', OLD.notes
        ),
        JSON_OBJECT(
            'id', NEW.id,
            'type', NEW.type,
            'reference_no', NEW.reference_no,
            'warehouse_id', NEW.warehouse_id,
            'sku', NEW.sku,
            'lot_no', NEW.lot_no,
            'quantity', NEW.quantity,
            'uom', NEW.uom,
            'from_location', NEW.from_location,
            'to_location', NEW.to_location,
            'notes', NEW.notes
        ),
        NOW()
    );
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `update_warehouse4_stats` AFTER INSERT ON `transactions` FOR EACH ROW BEGIN
    IF NEW.warehouse_id = 4 THEN
        -- Log would be updated here if we had a stats table
        -- For now, this is a placeholder
        SET @dummy = 1;
    END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `users`
--

CREATE TABLE `users` (
  `id` int(11) NOT NULL,
  `username` varchar(64) NOT NULL,
  `password_hash` varchar(255) NOT NULL,
  `role` enum('admin','user') NOT NULL DEFAULT 'admin',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `users`
--

INSERT INTO `users` (`id`, `username`, `password_hash`, `role`, `created_at`) VALUES
(2, 'admin', '$2y$10$f2AERZH67oQAK6gvxxAUBOl3DDnmfyWNgkIBcPfQEpdWZg0Ho4H.i', 'admin', '2025-09-02 01:58:16');

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_audit_trail`
-- (See below for the actual view)
--
CREATE TABLE `v_audit_trail` (
`id` bigint(20)
,`transaction_id` bigint(20)
,`user_id` int(11)
,`username` varchar(64)
,`action` varchar(100)
,`table_name` varchar(50)
,`record_id` bigint(20)
,`before_data` longtext
,`after_data` longtext
,`ip_address` varchar(45)
,`user_agent` varchar(255)
,`created_at` timestamp
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_available_stock`
-- (See below for the actual view)
--
CREATE TABLE `v_available_stock` (
`warehouse_id` int(11)
,`sku` varchar(100)
,`uom` varchar(20)
,`available_quantity` decimal(40,4)
,`item_name` varchar(255)
,`uom_mapping` text
,`warehouse_name` varchar(100)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_inventory_details`
-- (See below for the actual view)
--
CREATE TABLE `v_inventory_details` (
`id` bigint(20)
,`warehouse_id` int(11)
,`location_id` int(11)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`unit_price` decimal(15,2)
,`inventory_currency` enum('USD','THB','CNY')
,`status` varchar(20)
,`created_at` timestamp
,`expiry_date` date
,`location_code` varchar(50)
,`zone` varchar(20)
,`aisle` varchar(20)
,`rack` varchar(20)
,`level` varchar(20)
,`bin` varchar(50)
,`item_name` varchar(255)
,`category` varchar(100)
,`item_price` decimal(15,2)
,`item_currency` enum('USD','THB','CNY')
,`uom_mapping` text
,`min_stock` decimal(15,2)
,`total_value` decimal(33,6)
,`warehouse_name` varchar(100)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_pending_shipments_details`
-- (See below for the actual view)
--
CREATE TABLE `v_pending_shipments_details` (
`id` bigint(20)
,`warehouse_id` int(11)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`reference_no` varchar(100)
,`customer_name` varchar(255)
,`priority` enum('low','normal','high','urgent')
,`carrier` varchar(100)
,`tracking_no` varchar(100)
,`status` enum('pending','processing','shipped','cancelled')
,`notes` text
,`original_quantity` decimal(18,4)
,`original_uom` varchar(20)
,`allocation_method` varchar(10)
,`created_at` timestamp
,`updated_at` timestamp
,`item_name` varchar(255)
,`category` varchar(100)
,`price` decimal(15,2)
,`currency` enum('USD','THB','CNY')
,`uom_mapping` text
,`warehouse_name` varchar(100)
,`warehouse_name_local` varchar(100)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_transaction_stats`
-- (See below for the actual view)
--
CREATE TABLE `v_transaction_stats` (
`total_count` bigint(21)
,`inbound_count` decimal(22,0)
,`outbound_count` decimal(22,0)
,`transfer_count` decimal(22,0)
,`disposal_count` decimal(22,0)
,`sale_count` decimal(22,0)
,`adjustment_count` decimal(22,0)
,`total_sales_value` decimal(40,2)
,`transaction_date` date
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_warehouse1_inventory`
-- (See below for the actual view)
--
CREATE TABLE `v_warehouse1_inventory` (
`id` bigint(20)
,`warehouse_id` int(11)
,`location_id` int(11)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`unit_price` decimal(15,2)
,`inventory_currency` enum('USD','THB','CNY')
,`status` varchar(20)
,`created_at` timestamp
,`expiry_date` date
,`location_code` varchar(50)
,`item_name` varchar(255)
,`item_price` decimal(15,2)
,`item_currency` enum('USD','THB','CNY')
,`uom_mapping` text
,`min_stock` decimal(15,2)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_warehouse4_inventory`
-- (See below for the actual view)
--
CREATE TABLE `v_warehouse4_inventory` (
`id` bigint(20)
,`warehouse_id` int(11)
,`location_id` int(11)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`status` varchar(20)
,`created_at` timestamp
,`expiry_date` date
,`location_code` varchar(50)
,`item_name` varchar(255)
,`category` varchar(100)
,`price` decimal(15,2)
,`currency` enum('USD','THB','CNY')
,`material_type` varchar(5)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_warehouse4_pending`
-- (See below for the actual view)
--
CREATE TABLE `v_warehouse4_pending` (
`id` bigint(20)
,`type` enum('inbound','outbound','transfer','adjustment','disposal','sale','rework')
,`action_type` varchar(50)
,`reference_no` varchar(100)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`from_location` varchar(100)
,`to_location` varchar(100)
,`buyer` varchar(255)
,`price_per_unit` decimal(15,4)
,`total_value` decimal(18,2)
,`notes` text
,`defect_type` varchar(100)
,`status` enum('pending','completed','cancelled','processed','rework')
,`created_at` timestamp
,`item_name` varchar(255)
,`category` varchar(100)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_warehouse4_summary`
-- (See below for the actual view)
--
CREATE TABLE `v_warehouse4_summary` (
`item_type` varchar(15)
,`unique_items` bigint(21)
,`total_quantity` decimal(40,4)
,`uom` varchar(20)
,`estimated_value` decimal(55,6)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_warehouse4_transactions`
-- (See below for the actual view)
--
CREATE TABLE `v_warehouse4_transactions` (
`id` bigint(20)
,`type` enum('inbound','outbound','transfer','adjustment','disposal','sale','rework')
,`reference_no` varchar(100)
,`warehouse_id` int(11)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`from_location` varchar(100)
,`to_location` varchar(100)
,`notes` text
,`status` enum('pending','completed','cancelled','processed','rework')
,`created_at` timestamp
,`user_id` int(11)
,`username` varchar(64)
,`item_name` varchar(255)
,`category` varchar(100)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_warehouse_activities`
-- (See below for the actual view)
--
CREATE TABLE `v_warehouse_activities` (
`id` bigint(20)
,`type` enum('inbound','outbound','transfer','adjustment','disposal','sale','rework')
,`reference_no` varchar(100)
,`warehouse_id` int(11)
,`sku` varchar(100)
,`lot_no` varchar(100)
,`quantity` decimal(18,4)
,`uom` varchar(20)
,`from_location` varchar(100)
,`to_location` varchar(100)
,`notes` text
,`created_at` timestamp
,`user_id` int(11)
,`username` varchar(64)
,`item_name` varchar(255)
,`warehouse_name` varchar(100)
);

-- --------------------------------------------------------

--
-- Table structure for table `warehouses`
--

CREATE TABLE `warehouses` (
  `id` int(11) NOT NULL,
  `code` varchar(20) NOT NULL,
  `name` varchar(100) NOT NULL,
  `name_local` varchar(100) DEFAULT NULL,
  `type` varchar(50) DEFAULT NULL,
  `address` text DEFAULT NULL,
  `capacity` decimal(15,2) DEFAULT 0.00,
  `status` enum('active','inactive','maintenance') DEFAULT 'active',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
  `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `warehouses`
--

INSERT INTO `warehouses` (`id`, `code`, `name`, `name_local`, `type`, `address`, `capacity`, `status`, `created_at`, `updated_at`) VALUES
(1, 'WH1', 'Warehouse 1', '成品', 'Finished Goods', NULL, 0.00, 'active', '2025-08-31 12:55:41', '2025-08-31 12:55:41'),
(2, 'WH2', 'Warehouse 2', '低耗', 'Fast Moving', NULL, 0.00, 'active', '2025-08-31 12:55:41', '2025-08-31 12:55:41'),
(3, 'WH3', 'Warehouse 3', '原材料', 'Raw Materials', NULL, 0.00, 'active', '2025-08-31 12:55:41', '2025-08-31 12:55:41'),
(4, 'WH4', 'Warehouse 4', 'NG/废料', 'Scrap/Defects', NULL, 0.00, 'active', '2025-08-31 12:55:41', '2025-08-31 12:55:41');

--
-- Indexes for dumped tables
--

--
-- Indexes for table `audit_log`
--
ALTER TABLE `audit_log`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_transaction_id` (`transaction_id`),
  ADD KEY `idx_user_id` (`user_id`),
  ADD KEY `idx_created_at` (`created_at`),
  ADD KEY `idx_table_record` (`table_name`,`record_id`);

--
-- Indexes for table `categories`
--
ALTER TABLE `categories`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `name` (`name`);

--
-- Indexes for table `inventory`
--
ALTER TABLE `inventory`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `uniq_inv` (`warehouse_id`,`sku`,`lot_no`,`uom`),
  ADD KEY `idx_wh` (`warehouse_id`),
  ADD KEY `idx_sku` (`sku`),
  ADD KEY `idx_lot` (`lot_no`),
  ADD KEY `idx_inv_wh_sku_lot_uom` (`warehouse_id`,`sku`,`lot_no`,`uom`),
  ADD KEY `idx_location` (`location_id`),
  ADD KEY `idx_sku_wh` (`sku`,`warehouse_id`),
  ADD KEY `idx_inventory_warehouse_sku` (`warehouse_id`,`sku`),
  ADD KEY `idx_inventory_location` (`location_id`),
  ADD KEY `idx_inventory_sku_uom` (`sku`,`uom`),
  ADD KEY `idx_inventory_warehouse_sku_lot` (`warehouse_id`,`sku`,`lot_no`,`created_at`),
  ADD KEY `idx_inventory_warehouse_material` (`warehouse_id`,`material_type`),
  ADD KEY `idx_inventory_sku_warehouse` (`sku`,`warehouse_id`);

--
-- Indexes for table `items`
--
ALTER TABLE `items`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `sku` (`sku`),
  ADD KEY `idx_category` (`category`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_items_sku` (`sku`);

--
-- Indexes for table `locations`
--
ALTER TABLE `locations`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `location_code` (`location_code`),
  ADD KEY `idx_warehouse` (`warehouse_id`),
  ADD KEY `idx_zone` (`zone`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_locations_warehouse` (`warehouse_id`);

--
-- Indexes for table `pending_shipments`
--
ALTER TABLE `pending_shipments`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_warehouse` (`warehouse_id`),
  ADD KEY `idx_sku` (`sku`),
  ADD KEY `idx_status` (`status`),
  ADD KEY `idx_reference` (`reference_no`),
  ADD KEY `idx_created` (`created_at`),
  ADD KEY `idx_pending_shipments_warehouse_status` (`warehouse_id`,`status`),
  ADD KEY `idx_pending_warehouse_status` (`warehouse_id`,`status`),
  ADD KEY `idx_pending_shipments_warehouse_status_created` (`warehouse_id`,`status`,`created_at`);

--
-- Indexes for table `transactions`
--
ALTER TABLE `transactions`
  ADD PRIMARY KEY (`id`),
  ADD KEY `idx_wh` (`warehouse_id`),
  ADD KEY `idx_type` (`type`),
  ADD KEY `idx_sku` (`sku`),
  ADD KEY `idx_lot` (`lot_no`),
  ADD KEY `idx_ref` (`reference_no`),
  ADD KEY `idx_created` (`created_at`),
  ADD KEY `idx_tx_created` (`created_at`),
  ADD KEY `idx_tx_wh_type_created` (`warehouse_id`,`type`,`created_at`),
  ADD KEY `idx_created_at` (`created_at`),
  ADD KEY `idx_transactions_created` (`created_at`),
  ADD KEY `fk_transactions_user` (`user_id`),
  ADD KEY `idx_warehouse_status` (`warehouse_id`,`status`),
  ADD KEY `idx_transactions_warehouse_type_status` (`warehouse_id`,`type`,`status`),
  ADD KEY `idx_transactions_customer` (`customer_name`),
  ADD KEY `idx_transactions_warehouse_status` (`warehouse_id`,`status`),
  ADD KEY `idx_transactions_type_status` (`type`,`status`),
  ADD KEY `idx_transactions_warehouse_type_created` (`warehouse_id`,`type`,`created_at`),
  ADD KEY `idx_transfer_status` (`transfer_status`),
  ADD KEY `idx_from_warehouse` (`from_warehouse_id`),
  ADD KEY `idx_to_warehouse` (`to_warehouse_id`),
  ADD KEY `idx_transactions_sku` (`sku`),
  ADD KEY `idx_transactions_reference` (`reference_no`),
  ADD KEY `idx_transactions_type_created` (`type`,`created_at`);

--
-- Indexes for table `users`
--
ALTER TABLE `users`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `username` (`username`);

--
-- Indexes for table `warehouses`
--
ALTER TABLE `warehouses`
  ADD PRIMARY KEY (`id`),
  ADD UNIQUE KEY `code` (`code`);

--
-- AUTO_INCREMENT for dumped tables
--

--
-- AUTO_INCREMENT for table `audit_log`
--
ALTER TABLE `audit_log`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=83;

--
-- AUTO_INCREMENT for table `categories`
--
ALTER TABLE `categories`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=9;

--
-- AUTO_INCREMENT for table `inventory`
--
ALTER TABLE `inventory`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=38;

--
-- AUTO_INCREMENT for table `items`
--
ALTER TABLE `items`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=21;

--
-- AUTO_INCREMENT for table `locations`
--
ALTER TABLE `locations`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=13;

--
-- AUTO_INCREMENT for table `pending_shipments`
--
ALTER TABLE `pending_shipments`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=10;

--
-- AUTO_INCREMENT for table `transactions`
--
ALTER TABLE `transactions`
  MODIFY `id` bigint(20) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=83;

--
-- AUTO_INCREMENT for table `users`
--
ALTER TABLE `users`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=3;

--
-- AUTO_INCREMENT for table `warehouses`
--
ALTER TABLE `warehouses`
  MODIFY `id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

-- --------------------------------------------------------

--
-- Structure for view `v_audit_trail`
--
DROP TABLE IF EXISTS `v_audit_trail`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_audit_trail`  AS SELECT `a`.`id` AS `id`, `a`.`transaction_id` AS `transaction_id`, `a`.`user_id` AS `user_id`, `u`.`username` AS `username`, `a`.`action` AS `action`, `a`.`table_name` AS `table_name`, `a`.`record_id` AS `record_id`, `a`.`before_data` AS `before_data`, `a`.`after_data` AS `after_data`, `a`.`ip_address` AS `ip_address`, `a`.`user_agent` AS `user_agent`, `a`.`created_at` AS `created_at` FROM (`audit_log` `a` left join `users` `u` on(`a`.`user_id` = `u`.`id`)) ORDER BY `a`.`created_at` DESC ;

-- --------------------------------------------------------

--
-- Structure for view `v_available_stock`
--
DROP TABLE IF EXISTS `v_available_stock`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_available_stock`  AS SELECT `i`.`warehouse_id` AS `warehouse_id`, `i`.`sku` AS `sku`, `i`.`uom` AS `uom`, sum(`i`.`quantity`) AS `available_quantity`, `it`.`name` AS `item_name`, `it`.`uom_mapping` AS `uom_mapping`, `w`.`name` AS `warehouse_name` FROM ((`inventory` `i` left join `items` `it` on(`i`.`sku` = `it`.`sku`)) left join `warehouses` `w` on(`i`.`warehouse_id` = `w`.`id`)) WHERE `i`.`quantity` > 0 GROUP BY `i`.`warehouse_id`, `i`.`sku`, `i`.`uom`, `it`.`name`, `it`.`uom_mapping`, `w`.`name` ;

-- --------------------------------------------------------

--
-- Structure for view `v_inventory_details`
--
DROP TABLE IF EXISTS `v_inventory_details`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_inventory_details`  AS SELECT `i`.`id` AS `id`, `i`.`warehouse_id` AS `warehouse_id`, `i`.`location_id` AS `location_id`, `i`.`sku` AS `sku`, `i`.`lot_no` AS `lot_no`, `i`.`quantity` AS `quantity`, `i`.`uom` AS `uom`, `i`.`unit_price` AS `unit_price`, `i`.`currency` AS `inventory_currency`, `i`.`status` AS `status`, `i`.`created_at` AS `created_at`, `i`.`expiry_date` AS `expiry_date`, `l`.`location_code` AS `location_code`, `l`.`zone` AS `zone`, `l`.`aisle` AS `aisle`, `l`.`rack` AS `rack`, `l`.`level` AS `level`, `l`.`bin` AS `bin`, `it`.`name` AS `item_name`, `it`.`category` AS `category`, `it`.`price` AS `item_price`, `it`.`currency` AS `item_currency`, `it`.`uom_mapping` AS `uom_mapping`, `it`.`min_stock` AS `min_stock`, `it`.`price`* `i`.`quantity` AS `total_value`, `w`.`name` AS `warehouse_name` FROM (((`inventory` `i` left join `locations` `l` on(`i`.`location_id` = `l`.`id`)) left join `items` `it` on(`i`.`sku` = `it`.`sku`)) left join `warehouses` `w` on(`i`.`warehouse_id` = `w`.`id`)) ;

-- --------------------------------------------------------

--
-- Structure for view `v_pending_shipments_details`
--
DROP TABLE IF EXISTS `v_pending_shipments_details`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_pending_shipments_details`  AS SELECT `ps`.`id` AS `id`, `ps`.`warehouse_id` AS `warehouse_id`, `ps`.`sku` AS `sku`, `ps`.`lot_no` AS `lot_no`, `ps`.`quantity` AS `quantity`, `ps`.`uom` AS `uom`, `ps`.`reference_no` AS `reference_no`, `ps`.`customer_name` AS `customer_name`, `ps`.`priority` AS `priority`, `ps`.`carrier` AS `carrier`, `ps`.`tracking_no` AS `tracking_no`, `ps`.`status` AS `status`, `ps`.`notes` AS `notes`, `ps`.`original_quantity` AS `original_quantity`, `ps`.`original_uom` AS `original_uom`, `ps`.`allocation_method` AS `allocation_method`, `ps`.`created_at` AS `created_at`, `ps`.`updated_at` AS `updated_at`, `i`.`name` AS `item_name`, `i`.`category` AS `category`, `i`.`price` AS `price`, `i`.`currency` AS `currency`, `i`.`uom_mapping` AS `uom_mapping`, `w`.`name` AS `warehouse_name`, `w`.`name_local` AS `warehouse_name_local` FROM ((`pending_shipments` `ps` left join `items` `i` on(`ps`.`sku` = `i`.`sku`)) left join `warehouses` `w` on(`ps`.`warehouse_id` = `w`.`id`)) WHERE `ps`.`status` = 'pending' ;

-- --------------------------------------------------------

--
-- Structure for view `v_transaction_stats`
--
DROP TABLE IF EXISTS `v_transaction_stats`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_transaction_stats`  AS SELECT count(0) AS `total_count`, sum(case when `transactions`.`type` = 'inbound' then 1 else 0 end) AS `inbound_count`, sum(case when `transactions`.`type` = 'outbound' then 1 else 0 end) AS `outbound_count`, sum(case when `transactions`.`type` = 'transfer' then 1 else 0 end) AS `transfer_count`, sum(case when `transactions`.`type` = 'disposal' then 1 else 0 end) AS `disposal_count`, sum(case when `transactions`.`type` = 'sale' then 1 else 0 end) AS `sale_count`, sum(case when `transactions`.`type` = 'adjustment' then 1 else 0 end) AS `adjustment_count`, sum(case when `transactions`.`type` = 'sale' then coalesce(`transactions`.`total_value`,0) else 0 end) AS `total_sales_value`, cast(`transactions`.`created_at` as date) AS `transaction_date` FROM `transactions` GROUP BY cast(`transactions`.`created_at` as date) ;

-- --------------------------------------------------------

--
-- Structure for view `v_warehouse1_inventory`
--
DROP TABLE IF EXISTS `v_warehouse1_inventory`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_warehouse1_inventory`  AS SELECT `i`.`id` AS `id`, `i`.`warehouse_id` AS `warehouse_id`, `i`.`location_id` AS `location_id`, `i`.`sku` AS `sku`, `i`.`lot_no` AS `lot_no`, `i`.`quantity` AS `quantity`, `i`.`uom` AS `uom`, `i`.`unit_price` AS `unit_price`, `i`.`currency` AS `inventory_currency`, `i`.`status` AS `status`, `i`.`created_at` AS `created_at`, `i`.`expiry_date` AS `expiry_date`, `l`.`location_code` AS `location_code`, `it`.`name` AS `item_name`, `it`.`price` AS `item_price`, `it`.`currency` AS `item_currency`, `it`.`uom_mapping` AS `uom_mapping`, `it`.`min_stock` AS `min_stock` FROM ((`inventory` `i` left join `locations` `l` on(`i`.`location_id` = `l`.`id`)) left join `items` `it` on(`i`.`sku` = `it`.`sku`)) WHERE `i`.`warehouse_id` = 1 ;

-- --------------------------------------------------------

--
-- Structure for view `v_warehouse4_inventory`
--
DROP TABLE IF EXISTS `v_warehouse4_inventory`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_warehouse4_inventory`  AS SELECT `i`.`id` AS `id`, `i`.`warehouse_id` AS `warehouse_id`, `i`.`location_id` AS `location_id`, `i`.`sku` AS `sku`, `i`.`lot_no` AS `lot_no`, `i`.`quantity` AS `quantity`, `i`.`uom` AS `uom`, `i`.`status` AS `status`, `i`.`created_at` AS `created_at`, `i`.`expiry_date` AS `expiry_date`, `l`.`location_code` AS `location_code`, `it`.`name` AS `item_name`, `it`.`category` AS `category`, `it`.`price` AS `price`, `it`.`currency` AS `currency`, CASE WHEN `it`.`category` like '%NG%' THEN 'NG' WHEN `it`.`category` like '%Scrap%' THEN 'Scrap' ELSE 'Other' END AS `material_type` FROM ((`inventory` `i` left join `locations` `l` on(`i`.`location_id` = `l`.`id`)) left join `items` `it` on(`i`.`sku` = `it`.`sku`)) WHERE `i`.`warehouse_id` = 4 ;

-- --------------------------------------------------------

--
-- Structure for view `v_warehouse4_pending`
--
DROP TABLE IF EXISTS `v_warehouse4_pending`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_warehouse4_pending`  AS SELECT `t`.`id` AS `id`, `t`.`type` AS `type`, `t`.`action_type` AS `action_type`, `t`.`reference_no` AS `reference_no`, `t`.`sku` AS `sku`, `t`.`lot_no` AS `lot_no`, `t`.`quantity` AS `quantity`, `t`.`uom` AS `uom`, `t`.`from_location` AS `from_location`, `t`.`to_location` AS `to_location`, `t`.`buyer` AS `buyer`, `t`.`price_per_unit` AS `price_per_unit`, `t`.`total_value` AS `total_value`, `t`.`notes` AS `notes`, `t`.`defect_type` AS `defect_type`, `t`.`status` AS `status`, `t`.`created_at` AS `created_at`, `i`.`name` AS `item_name`, `i`.`category` AS `category` FROM (`transactions` `t` left join `items` `i` on(`t`.`sku` = `i`.`sku`)) WHERE `t`.`warehouse_id` = 4 AND `t`.`status` = 'pending' ORDER BY `t`.`created_at` DESC ;

-- --------------------------------------------------------

--
-- Structure for view `v_warehouse4_summary`
--
DROP TABLE IF EXISTS `v_warehouse4_summary`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_warehouse4_summary`  AS SELECT CASE WHEN `i`.`sku` like 'NG-%' THEN 'NG Items' WHEN `i`.`sku` like 'SCRAP-%' THEN 'Scrap Materials' ELSE 'Other' END AS `item_type`, count(distinct `i`.`sku`) AS `unique_items`, sum(`i`.`quantity`) AS `total_quantity`, `i`.`uom` AS `uom`, sum(`i`.`quantity` * coalesce(`it`.`price`,0)) AS `estimated_value` FROM (`inventory` `i` left join `items` `it` on(`i`.`sku` = `it`.`sku`)) WHERE `i`.`warehouse_id` = 4 GROUP BY CASE WHEN `i`.`sku` like 'NG-%' THEN 'NG Items' WHEN `i`.`sku` like 'SCRAP-%' THEN 'Scrap Materials' ELSE 'Other' END, `i`.`uom` ;

-- --------------------------------------------------------

--
-- Structure for view `v_warehouse4_transactions`
--
DROP TABLE IF EXISTS `v_warehouse4_transactions`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_warehouse4_transactions`  AS SELECT `t`.`id` AS `id`, `t`.`type` AS `type`, `t`.`reference_no` AS `reference_no`, `t`.`warehouse_id` AS `warehouse_id`, `t`.`sku` AS `sku`, `t`.`lot_no` AS `lot_no`, `t`.`quantity` AS `quantity`, `t`.`uom` AS `uom`, `t`.`from_location` AS `from_location`, `t`.`to_location` AS `to_location`, `t`.`notes` AS `notes`, `t`.`status` AS `status`, `t`.`created_at` AS `created_at`, `t`.`user_id` AS `user_id`, `u`.`username` AS `username`, `i`.`name` AS `item_name`, `i`.`category` AS `category` FROM ((`transactions` `t` left join `users` `u` on(`t`.`user_id` = `u`.`id`)) left join `items` `i` on(`t`.`sku` = `i`.`sku`)) WHERE `t`.`warehouse_id` = 4 ORDER BY `t`.`created_at` DESC ;

-- --------------------------------------------------------

--
-- Structure for view `v_warehouse_activities`
--
DROP TABLE IF EXISTS `v_warehouse_activities`;

CREATE ALGORITHM=UNDEFINED DEFINER=`warehous`@`localhost` SQL SECURITY DEFINER VIEW `v_warehouse_activities`  AS SELECT `t`.`id` AS `id`, `t`.`type` AS `type`, `t`.`reference_no` AS `reference_no`, `t`.`warehouse_id` AS `warehouse_id`, `t`.`sku` AS `sku`, `t`.`lot_no` AS `lot_no`, `t`.`quantity` AS `quantity`, `t`.`uom` AS `uom`, `t`.`from_location` AS `from_location`, `t`.`to_location` AS `to_location`, `t`.`notes` AS `notes`, `t`.`created_at` AS `created_at`, `t`.`user_id` AS `user_id`, `u`.`username` AS `username`, `i`.`name` AS `item_name`, `w`.`name` AS `warehouse_name` FROM (((`transactions` `t` left join `users` `u` on(`t`.`user_id` = `u`.`id`)) left join `items` `i` on(`t`.`sku` = `i`.`sku`)) left join `warehouses` `w` on(`t`.`warehouse_id` = `w`.`id`)) ORDER BY `t`.`created_at` DESC ;

--
-- Constraints for dumped tables
--

--
-- Constraints for table `pending_shipments`
--
ALTER TABLE `pending_shipments`
  ADD CONSTRAINT `fk_pending_warehouse` FOREIGN KEY (`warehouse_id`) REFERENCES `warehouses` (`id`) ON DELETE CASCADE;

--
-- Constraints for table `transactions`
--
ALTER TABLE `transactions`
  ADD CONSTRAINT `fk_from_warehouse` FOREIGN KEY (`from_warehouse_id`) REFERENCES `warehouses` (`id`) ON DELETE SET NULL,
  ADD CONSTRAINT `fk_to_warehouse` FOREIGN KEY (`to_warehouse_id`) REFERENCES `warehouses` (`id`) ON DELETE SET NULL,
  ADD CONSTRAINT `fk_transactions_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE SET NULL;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
