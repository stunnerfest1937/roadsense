# RoadSense Lite 🚗
### Android-Based Crowdsourced Road Condition Monitoring System

RoadSense Lite is an Android-based road-condition monitoring project that aims to estimate road surface quality using smartphone accelerometer and GPS data.

The system will collect motion data during vehicle journeys, process it using machine-learning techniques, associate road irregularities with geographical locations, and eventually help users compare alternative routes based on estimated road conditions, distance and travel time.

> **Project:** EDI Project 1  
> **Institution:** Vishwakarma Institute of Technology, Pune  
> **Department:** Information Technology  
> **Development Target:** Android  
> **Application Framework:** Flutter  
> **Project Status:** Prototype and Android application development phase

---

## 1. Problem Statement

Existing navigation applications primarily help users choose routes based on distance and estimated travel time. However, they provide limited information about actual road-surface conditions.

Potholes, bumps and uneven surfaces can affect vehicle safety, comfort and travel efficiency.

RoadSense Lite aims to address this problem through a smartphone-based monitoring system that collects road-motion observations and uses machine learning and geographical data to estimate road conditions.

## 2. Project Aim

To develop an Android-based smartphone application for crowdsourced road-condition monitoring using GPS and accelerometer data to estimate road surface quality, map road irregularities and assist users in comparing alternative routes based on road conditions.

## 3. Objectives

- Develop an Android application using Flutter.
- Collect accelerometer and GPS data directly from the smartphone.
- Implement user-controlled journey tracking with background data collection.
- Process sensor readings and extract statistical features.
- Develop and validate a machine-learning model using real-world road data.
- Associate detected events with geographical coordinates and road segments.
- Aggregate observations collected from multiple users.
- Provide a route-comparison interface based on road quality, distance and estimated travel time.

## 4. How the Proposed System Will Work

1. **Enter Destination:** The user enters their starting point and destination.
2. **Retrieve Routes:** The application retrieves available route alternatives using a mapping and routing service.
3. **Start Journey:** The user starts journey tracking.
4. **Collect Sensor Data:** The Android phone collects accelerometer and GPS readings, including timestamps and location information.
5. **Process Data:** Sensor readings are divided into time windows and converted into statistical features.
6. **Estimate Road Conditions:** A trained machine-learning model analyses motion patterns and estimates road-surface conditions.
7. **Map Observations:** Observations are associated with geographical locations and road segments.
8. **Crowdsourced Aggregation:** Data from multiple journeys is combined to improve road-condition estimates.
9. **Compare Routes:** Users can compare routes using estimated road conditions, distance and travel time.

## 5. Current Development Progress

The project initially started as a Python-based prototype using a smartphone accelerometer and phyphox.

### Completed Prototype Work

- Configured the Python development environment on Windows.
- Established smartphone accelerometer data acquisition using phyphox.
- Successfully transferred sensor readings from the phone to the laptop over Wi-Fi.
- Implemented Python-based sensor-data recording.
- Stored collected readings in CSV files.
- Implemented initial feature extraction using statistical parameters.
- Developed a Streamlit dashboard for displaying live sensor readings, graphs and data tables.
- Generated an initial feature dataset containing 47 windows.

### Initial Dataset

| Class | Feature Windows |
|---|---:|
| Normal | 23 |
| Small Bump | 12 |
| Strong Impact | 12 |
| **Total** | **47** |

The initial dataset is small and class-imbalanced. It is not sufficient for reliable machine-learning validation.

### Existing Prototype Limitations

- Sensor acquisition currently depends on phyphox and a common Wi-Fi network.
- The initial data was collected through controlled indoor phone movements.
- The Random Forest model has not been successfully integrated into the working dashboard.
- Model loading encountered a Windows Application Control restriction.
- Real-road data collection and validation are pending.

**The existing prototype demonstrates sensor acquisition, initial data processing and dashboard functionality. It does not yet demonstrate validated real-world pothole detection.**

## 6. New Development Direction: Android Application

The next development phase will move sensor acquisition directly onto the Android smartphone.

This will eliminate the need for:
- phyphox during normal application operation.
- A laptop to collect sensor readings.
- A shared Wi-Fi connection between the phone and laptop.

The smartphone will act as the sensor collection device and will communicate with the backend through an internet connection when available.

### Planned Android Features

- Direct accelerometer data collection.
- GPS-based location tracking.
- Journey start and stop controls.
- Background journey monitoring using an Android foreground service.
- Local data storage for offline operation.
- Batch uploading of journey observations.
- Road-condition estimation.
- Geographical mapping of road observations.

Background collection will be user-controlled and will use the required Android permissions and persistent notification.

## 7. Proposed Technology Stack

| Layer | Technology |
|---|---|
| Mobile application | Flutter |
| Main application language | Dart |
| Android native integration | Kotlin |
| Accelerometer | Android SensorManager |
| Location tracking | Android Location Services |
| Background collection | Android Foreground Service |
| Local offline storage | SQLite |
| Backend API | Python FastAPI |
| Machine learning | Python, Scikit-learn |
| Data processing | NumPy, Pandas |
| Central database | SQLite for the prototype (`backend/roadsense.db`); PostgreSQL when `DATABASE_URL` is set; PostGIS is the planned upgrade |
| Maps and routing | Google Maps Platform or MapLibre with a routing provider |

### Database Architecture

The proposed architecture distinguishes between local and central data storage:

- **SQLite (phone):** local storage on the Android device that buffers journeys when there is no internet.
- **SQLite (server, current):** the backend stores readings, events, journey cells and batches in `backend/roadsense.db`. This is enough for a laptop demo.
- **PostgreSQL (server, hosted):** used instead of the SQLite file when `DATABASE_URL` is set, so a hosted server keeps its data across restarts (`backend/app/db.py`).
- **PostGIS (planned):** a PostgreSQL extension for spatial indexes and true road-segment matching.

The Android application will upload stored observations to the backend in batches when connectivity is available.

Road mapping currently uses a ~28 m grid of cells (`backend/app/cells.py`) as a simple stand-in for full map-matching; PostGIS would replace this.

## 8. Proposed System Architecture

```text
             ANDROID SMARTPHONE
                     |
          +----------+----------+
          |                     |
     Accelerometer           GPS
          |                     |
          +----------+----------+
                     |
             Sensor Collection
                     |
             Data Preprocessing
                     |
              Feature Extraction
                     |
              ML Classification
                     |
             Road Observations
                     |
              Local Data Storage
                     |
               Internet Upload
                     |
                     v
             PYTHON FASTAPI
                  BACKEND
                     |
                     v
               DATABASE
       (SQLite now, PostGIS later)
                     |
          Road Segment Aggregation
                     |
             Road Quality Scores
                     |
                     v
              ANDROID APP
                     |
              Route Comparison
```

*This is the proposed architecture; the complete pipeline has not yet been implemented.*

## 9. Machine Learning Approach

The initial prototype uses statistical features extracted from accelerometer readings.

The acceleration magnitude is calculated as:

\[
A = \sqrt{X^2 + Y^2 + Z^2}
\]

The readings are divided into fixed-size windows.

Initial configuration:
- Window size: 125 readings.
- Hop size: 62 readings.

Features currently extracted:
- Mean magnitude.
- Standard deviation.
- Maximum magnitude.
- Minimum magnitude.
- Peak-to-peak range.
- Mean absolute change.
- Maximum absolute change.

A Random Forest classifier is planned for the initial classification approach.

The initial prototype uses three intended classes:

- `normal`
- `small_bump`
- `strong_impact`

These classes are preliminary motion-event labels. Their relationship to actual road conditions must be established through real-world data collection and validation.

## 10. Development Roadmap

| Milestone | Description | Status |
|---|---|---|
| 1 | Initial Python and phyphox prototype | Completed |
| 2 | Initial feature extraction and Streamlit dashboard | Completed |
| 3 | Flutter and Android development environment setup | In progress |
| 4 | Direct Android accelerometer and GPS collection | Planned |
| 5 | Background journey monitoring | Planned |
| 6 | Local storage and backend integration | Planned |
| 7 | Real-world dataset collection and ML validation | Planned |
| 8 | GPS-based road-segment mapping | Planned |
| 9 | Crowdsourced road-condition aggregation | Planned |
| 10 | Alternative route comparison | Planned |

## 11. Future Scope

- Improved road-condition estimation using larger real-world datasets.
- More reliable road-segment quality scores.
- Crowdsourced road-condition updates.
- Historical road-condition information.
- Road-irregularity alerts.
- Route recommendations considering road quality, distance and travel time.
- Expansion to additional mobile platforms after the Android implementation is stable.

## 12. Important Technical Considerations

Road-condition estimation can be affected by:
- Smartphone placement and orientation.
- Vehicle speed and suspension characteristics.
- Braking, acceleration and turning.
- Differences between vehicle types.
- GPS accuracy.
- Battery consumption and Android background-execution restrictions.

The system will need to account for these factors during testing and model validation.

Road segments without sufficient observations should be displayed as **Insufficient Data**, rather than automatically receiving a poor road-condition rating.

## 13. Project Disclaimer

RoadSense Lite is currently under development.

The existing Python prototype demonstrates initial accelerometer data collection, feature extraction and dashboard functionality under controlled conditions.

Direct Android sensor collection, background monitoring, validated real-world road-condition estimation, crowdsourced mapping and route comparison are planned development features.

Project progress and model performance will be updated as these features are implemented and tested.

---

**RoadSense Lite — Towards Smarter, Data-Driven Road Travel.**
