/*M!999999\- enable the sandbox mode */ 
-- MariaDB dump 10.19  Distrib 10.5.29-MariaDB, for Linux (x86_64)
--
-- Host: localhost    Database: proyecto_clase
-- ------------------------------------------------------
-- Server version	10.5.29-MariaDB

/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;
/*!40103 SET @OLD_TIME_ZONE=@@TIME_ZONE */;
/*!40103 SET TIME_ZONE='+00:00' */;
/*!40014 SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0 */;
/*!40014 SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0 */;
/*!40101 SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_AUTO_VALUE_ON_ZERO' */;
/*!40111 SET @OLD_SQL_NOTES=@@SQL_NOTES, SQL_NOTES=0 */;

--
-- Current Database: `proyecto_clase`
--

CREATE DATABASE /*!32312 IF NOT EXISTS*/ `proyecto_clase` /*!40100 DEFAULT CHARACTER SET latin1 COLLATE latin1_swedish_ci */;

USE `proyecto_clase`;

--
-- Table structure for table `cobertura_salud`
--

/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!40101 SET character_set_client = utf8mb4 */;
CREATE TABLE IF NOT EXISTS `cobertura_salud` (
  `anio` int(11) NOT NULL,
  `pais` varchar(30) NOT NULL,
  `codigo_pais` varchar(3) NOT NULL,
  `indice_uhc` double DEFAULT NULL,
  `estado_datos` varchar(100) DEFAULT NULL,
  PRIMARY KEY (`anio`,`codigo_pais`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;

--
-- Table structure for table `indicadores`
--

/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!40101 SET character_set_client = utf8mb4 */;
CREATE TABLE IF NOT EXISTS `indicadores` (
  `anio` int(11) NOT NULL,
  `pais` varchar(30) NOT NULL,
  `codigo_pais` varchar(3) NOT NULL,
  `pib_usd` double DEFAULT NULL,
  `agricultura_pct_pib` double DEFAULT NULL,
  `industria_pct_pib` double DEFAULT NULL,
  `servicios_pct_pib` double DEFAULT NULL,
  `exportaciones_usd` double DEFAULT NULL,
  `importaciones_usd` double DEFAULT NULL,
  `electricidad_pct` double DEFAULT NULL,
  `electricidad_urbana_pct` double DEFAULT NULL,
  `electricidad_rural_pct` double DEFAULT NULL,
  `gasto_publico_salud_pct_pib` double DEFAULT NULL,
  `usuarios_internet_pct` double DEFAULT NULL,
  `balanza_comercial_usd` double DEFAULT NULL,
  `idh` double DEFAULT NULL,
  `poblacion_total` bigint(20) DEFAULT NULL,
  `estado_datos` text DEFAULT NULL,
  PRIMARY KEY (`anio`,`codigo_pais`)
) ENGINE=InnoDB DEFAULT CHARSET=latin1 COLLATE=latin1_swedish_ci;
/*!40101 SET character_set_client = @saved_cs_client */;

--
-- Table structure for table `poblacion_departamentos`
--

/*!40101 SET @saved_cs_client     = @@character_set_client */;
/*!40101 SET character_set_client = utf8mb4 */;
CREATE TABLE IF NOT EXISTS `poblacion_departamentos` (
  `anio` int(11) NOT NULL,
  `codigo_pais` varchar(3) NOT NULL,
  `departamento` varchar(60) NOT NULL,
  `poblacion` bigint(20) DEFAULT NULL,
  `estado_datos` varchar(100) DEFAULT NULL,
  PRIMARY KEY (`anio`,`codigo_pais`,`departamento`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
/*!40101 SET character_set_client = @saved_cs_client */;
/*!40103 SET TIME_ZONE=@OLD_TIME_ZONE */;

/*!40101 SET SQL_MODE=@OLD_SQL_MODE */;
/*!40014 SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS */;
/*!40014 SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS */;
/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
/*!40111 SET SQL_NOTES=@OLD_SQL_NOTES */;

-- Dump completed on 2026-12-06 22:48:05
