-- vanta-mechanicjob tables. Created on start by vanta-core's ExecuteSqlFile; existing tables are left alone.

-- Per-plate state of player-owned vehicles: installed tiers, service, stance... as JSON, one key per
-- feature module (see API.md, Mech.Vehicle).
CREATE TABLE IF NOT EXISTS `vanta_mech_vehicles` (
    `plate` VARCHAR(16) NOT NULL,
    `data` LONGTEXT NOT NULL,
    `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`plate`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
