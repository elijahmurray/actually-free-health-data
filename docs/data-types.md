# Every data type

What each type is called in the payload, where it goes, and which iOS version has it. Units are fixed: the app always
converts to the unit shown (`m` is meters). The list matches the HealthKit identifiers of the iOS 27.3 SDK
(`python3 scripts/check_healthkit_types.py` checks that). The app shows only what your iOS version has.

## Activity

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `workouts` | Workouts | `workouts` | see README | 17+ |
| `step_count` | Steps | `metrics` | `count` | 17+ |
| `active_energy` | Active energy | `metrics` | `kcal` | 17+ |
| `apple_exercise_time` | Exercise minutes | `metrics` | `min` | 17+ |
| `basal_energy_burned` | Resting energy | `metrics` | `kcal` | 17+ |
| `walking_running_distance` | Walking + running distance | `metrics` | `m` | 17+ |
| `flights_climbed` | Flights climbed | `metrics` | `count` | 17+ |
| `apple_move_time` | Move minutes | `metrics` | `min` | 17+ |
| `apple_stand_time` | Stand minutes | `metrics` | `min` | 17+ |
| `apple_stand_hour` | Stand hours | `categories` | `stood`, `idle` | 17+ |
| `activity_summary` | Activity rings | `activitySummaries` | see README | 17+ |
| `physical_effort` | Physical effort | `metrics` | `kcal/(kg*hr)` | 17+ |
| `push_count` | Wheelchair pushes | `metrics` | `count` | 17+ |
| `wheelchair_distance` | Wheelchair distance | `metrics` | `m` | 17+ |
| `nike_fuel` | NikeFuel | `metrics` | `count` | 17+ |

## Workout details

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `workout_effort_score` | Workout effort | `metrics` | `appleEffortScore` | 18+ |
| `estimated_workout_effort_score` | Estimated workout effort | `metrics` | `appleEffortScore` | 18+ |
| `running_speed` | Running speed | `metrics` | `m/s` | 17+ |
| `running_power` | Running power | `metrics` | `W` | 17+ |
| `running_stride_length` | Running stride length | `metrics` | `m` | 17+ |
| `running_vertical_oscillation` | Running vertical oscillation | `metrics` | `cm` | 17+ |
| `running_ground_contact_time` | Running ground contact time | `metrics` | `ms` | 17+ |
| `cycling_distance` | Cycling distance | `metrics` | `m` | 17+ |
| `cycling_speed` | Cycling speed | `metrics` | `m/s` | 17+ |
| `cycling_power` | Cycling power | `metrics` | `W` | 17+ |
| `cycling_cadence` | Cycling cadence | `metrics` | `count/min` | 17+ |
| `cycling_functional_threshold_power` | Cycling FTP | `metrics` | `W` | 17+ |
| `swimming_distance` | Swimming distance | `metrics` | `m` | 17+ |
| `swimming_stroke_count` | Swimming strokes | `metrics` | `count` | 17+ |
| `rowing_distance` | Rowing distance | `metrics` | `m` | 18+ |
| `rowing_speed` | Rowing speed | `metrics` | `m/s` | 18+ |
| `paddle_sports_distance` | Paddle sports distance | `metrics` | `m` | 18+ |
| `paddle_sports_speed` | Paddle sports speed | `metrics` | `m/s` | 18+ |
| `cross_country_skiing_distance` | Cross-country skiing distance | `metrics` | `m` | 18+ |
| `cross_country_skiing_speed` | Cross-country skiing speed | `metrics` | `m/s` | 18+ |
| `distance_downhill_snow_sports` | Downhill snow sports distance | `metrics` | `m` | 17+ |
| `skating_sports_distance` | Skating sports distance | `metrics` | `m` | 18+ |
| `underwater_depth` | Underwater depth | `metrics` | `m` | 17+ |
| `underwater_temperature` | Water temperature | `metrics` | `degC` | 17+ |

## Heart

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `heart_rate` | Heart rate | `metrics` | `count/min` | 17+ |
| `resting_heart_rate` | Resting heart rate | `metrics` | `count/min` | 17+ |
| `heart_rate_variability` | Heart rate variability | `metrics` | `ms` | 17+ |
| `heart_rate_variability_rmssd` | HRV (RMSSD) | `metrics` | `ms` | 27+ |
| `heartbeat_series` | Beat-to-beat series | `heartbeatSeries` | see README | 17+ |
| `walking_heart_rate_average` | Walking heart rate | `metrics` | `count/min` | 17+ |
| `cardio_recovery` | Heart rate recovery | `metrics` | `count/min` | 17+ |
| `vo2_max` | VO2 max | `metrics` | `ml/(kg*min)` | 17+ |
| `ecg` | ECG | `ecg` | see README | 17+ |
| `low_heart_rate_event` | Low heart rate alerts | `categories` | `event` | 17+ |
| `high_heart_rate_event` | High heart rate alerts | `categories` | `event` | 17+ |
| `irregular_heart_rhythm_event` | Irregular rhythm alerts | `categories` | `event` | 17+ |
| `atrial_fibrillation_burden` | AFib burden | `metrics` | `%` | 17+ |
| `low_cardio_fitness_event` | Low cardio fitness alerts | `categories` | `lowFitness` | 17+ |
| `hypertension_event` | Hypertension alerts | `categories` | `event` | 26.2+ |
| `blood_pressure_systolic` | Blood pressure, systolic | `metrics` | `mmHg` | 17+ |
| `blood_pressure_diastolic` | Blood pressure, diastolic | `metrics` | `mmHg` | 17+ |
| `blood_pressure` | Blood pressure pairs | `correlations` | see README | 17+ |
| `peripheral_perfusion_index` | Peripheral perfusion index | `metrics` | `%` | 17+ |

## Sleep

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `sleep_analysis` | Sleep | `sleep` | see README | 17+ |
| `apple_sleeping_wrist_temperature` | Wrist temperature | `metrics` | `degC` | 17+ |
| `breathing_disturbances` | Breathing disturbances | `metrics` | `count` | 18+ |
| `sleep_apnea_event` | Sleep apnea alerts | `categories` | `event` | 18+ |

## Body measurements

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `weight_body_mass` | Body weight | `metrics` | `kg` | 17+ |
| `body_fat_percentage` | Body fat | `metrics` | `%` | 17+ |
| `lean_body_mass` | Lean body mass | `metrics` | `kg` | 17+ |
| `body_mass_index` | Body mass index | `metrics` | `count` | 17+ |
| `height` | Height | `metrics` | `cm` | 17+ |
| `waist_circumference` | Waist circumference | `metrics` | `cm` | 17+ |
| `hip_circumference` | Hip circumference | `metrics` | `cm` | 27.3+ |
| `electrodermal_activity` | Electrodermal activity | `metrics` | `mcS` | 17+ |

## Vitals and breathing

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `respiratory_rate` | Respiratory rate | `metrics` | `count/min` | 17+ |
| `blood_oxygen_saturation` | Blood oxygen | `metrics` | `%` | 17+ |
| `body_temperature` | Body temperature | `metrics` | `degC` | 17+ |
| `blood_glucose` | Blood glucose | `metrics` | `mg/dL` | 17+ |
| `insulin_delivery` | Insulin delivery | `metrics` | `IU` | 17+ |
| `forced_vital_capacity` | Forced vital capacity | `metrics` | `L` | 17+ |
| `forced_expiratory_volume_1` | Forced expiratory volume, 1 s | `metrics` | `L` | 17+ |
| `peak_expiratory_flow_rate` | Peak expiratory flow | `metrics` | `L/min` | 17+ |
| `inhaler_usage` | Inhaler usage | `metrics` | `count` | 17+ |

## Nutrition

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `dietary_energy` | Dietary energy | `metrics` | `kcal` | 17+ |
| `protein` | Protein | `metrics` | `g` | 17+ |
| `carbohydrates` | Carbohydrates | `metrics` | `g` | 17+ |
| `total_fat` | Total fat | `metrics` | `g` | 17+ |
| `fiber` | Fiber | `metrics` | `g` | 17+ |
| `dietary_sugar` | Sugar | `metrics` | `g` | 17+ |
| `caffeine` | Caffeine | `metrics` | `mg` | 17+ |
| `dietary_water` | Water | `metrics` | `mL` | 17+ |
| `alcohol_consumption` | Alcoholic drinks | `metrics` | `count` | 17+ |
| `blood_alcohol_content` | Blood alcohol content | `metrics` | `%` | 17+ |
| `food` | Meals | `correlations` | see README | 17+ |
| `saturated_fat` | Saturated fat | `metrics` | `g` | 17+ |
| `monounsaturated_fat` | Monounsaturated fat | `metrics` | `g` | 17+ |
| `polyunsaturated_fat` | Polyunsaturated fat | `metrics` | `g` | 17+ |
| `cholesterol` | Cholesterol | `metrics` | `mg` | 17+ |
| `sodium` | Sodium | `metrics` | `mg` | 17+ |
| `potassium` | Potassium | `metrics` | `mg` | 17+ |
| `calcium` | Calcium | `metrics` | `mg` | 17+ |
| `magnesium` | Magnesium | `metrics` | `mg` | 17+ |
| `phosphorus` | Phosphorus | `metrics` | `mg` | 17+ |
| `chloride` | Chloride | `metrics` | `mg` | 17+ |
| `iron` | Iron | `metrics` | `mg` | 17+ |
| `zinc` | Zinc | `metrics` | `mg` | 17+ |
| `copper` | Copper | `metrics` | `mg` | 17+ |
| `manganese` | Manganese | `metrics` | `mg` | 17+ |
| `iodine` | Iodine | `metrics` | `mcg` | 17+ |
| `selenium` | Selenium | `metrics` | `mcg` | 17+ |
| `chromium` | Chromium | `metrics` | `mcg` | 17+ |
| `molybdenum` | Molybdenum | `metrics` | `mcg` | 17+ |
| `vitamin_a` | Vitamin A | `metrics` | `mcg` | 17+ |
| `vitamin_c` | Vitamin C | `metrics` | `mg` | 17+ |
| `vitamin_d` | Vitamin D | `metrics` | `mcg` | 17+ |
| `vitamin_e` | Vitamin E | `metrics` | `mg` | 17+ |
| `vitamin_k` | Vitamin K | `metrics` | `mcg` | 17+ |
| `vitamin_b6` | Vitamin B6 | `metrics` | `mg` | 17+ |
| `vitamin_b12` | Vitamin B12 | `metrics` | `mcg` | 17+ |
| `thiamin` | Thiamin (B1) | `metrics` | `mg` | 17+ |
| `riboflavin` | Riboflavin (B2) | `metrics` | `mg` | 17+ |
| `niacin` | Niacin (B3) | `metrics` | `mg` | 17+ |
| `pantothenic_acid` | Pantothenic acid (B5) | `metrics` | `mg` | 17+ |
| `biotin` | Biotin (B7) | `metrics` | `mcg` | 17+ |
| `folate` | Folate (B9) | `metrics` | `mcg` | 17+ |

## Mobility

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `walking_speed` | Walking speed | `metrics` | `m/s` | 17+ |
| `walking_step_length` | Walking step length | `metrics` | `cm` | 17+ |
| `walking_asymmetry_percentage` | Walking asymmetry | `metrics` | `%` | 17+ |
| `walking_double_support_percentage` | Double support time | `metrics` | `%` | 17+ |
| `apple_walking_steadiness` | Walking steadiness | `metrics` | `%` | 17+ |
| `apple_walking_steadiness_event` | Walking steadiness alerts | `categories` | `initialLow`, `initialVeryLow`, `repeatLow`, `repeatVeryLow` | 17+ |
| `six_minute_walking_test_distance` | Six-minute walk | `metrics` | `m` | 17+ |
| `stair_speed_up` | Stair speed, up | `metrics` | `m/s` | 17+ |
| `stair_speed_down` | Stair speed, down | `metrics` | `m/s` | 17+ |
| `number_of_times_fallen` | Falls | `metrics` | `count` | 17+ |

## Hearing

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `environmental_audio_exposure` | Environmental sound levels | `metrics` | `dBASPL` | 17+ |
| `headphone_audio_exposure` | Headphone audio levels | `metrics` | `dBASPL` | 17+ |
| `environmental_sound_reduction` | Environmental sound reduction | `metrics` | `dBASPL` | 17+ |
| `environmental_audio_exposure_event` | Loud environment alerts | `categories` | `momentaryLimit` | 17+ |
| `headphone_audio_exposure_event` | Headphone alerts | `categories` | `sevenDayLimit` | 17+ |
| `audiogram` | Audiograms | `audiograms` | see README | 17+ |

## Other

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `time_in_daylight` | Time in daylight | `metrics` | `min` | 17+ |
| `uv_exposure` | UV exposure | `metrics` | `count` | 17+ |
| `mindful_minutes` | Mindful minutes | `categories` | `event` | 17+ |
| `handwashing` | Handwashing | `categories` | `event` | 17+ |
| `toothbrushing` | Toothbrushing | `categories` | `event` | 17+ |

## Symptoms (sensitive)

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `abdominal_cramps` | Abdominal cramps | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `acne` | Acne | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `appetite_changes` | Appetite changes | `categories` | `unspecified`, `noChange`, `decreased`, `increased` | 17+ |
| `bladder_incontinence` | Bladder incontinence | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `bloating` | Bloating | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `breast_pain` | Breast pain | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `chest_tightness_or_pain` | Chest tightness or pain | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `chills` | Chills | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `constipation` | Constipation | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `coughing` | Coughing | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `diarrhea` | Diarrhea | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `dizziness` | Dizziness | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `dry_skin` | Dry skin | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `fainting` | Fainting | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `fatigue` | Fatigue | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `fever` | Fever | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `generalized_body_ache` | Body and muscle ache | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `hair_loss` | Hair loss | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `headache` | Headache | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `heartburn` | Heartburn | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `hot_flashes` | Hot flashes | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `loss_of_smell` | Loss of smell | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `loss_of_taste` | Loss of taste | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `lower_back_pain` | Lower back pain | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `memory_lapse` | Memory lapse | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `mood_changes` | Mood changes | `categories` | `present`, `notPresent` | 17+ |
| `nausea` | Nausea | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `night_sweats` | Night sweats | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `pelvic_pain` | Pelvic pain | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `rapid_pounding_or_fluttering_heartbeat` | Rapid or fluttering heartbeat | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `runny_nose` | Runny nose | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `shortness_of_breath` | Shortness of breath | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `sinus_congestion` | Sinus congestion | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `skipped_heartbeat` | Skipped heartbeat | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `sleep_changes` | Sleep changes | `categories` | `present`, `notPresent` | 17+ |
| `sore_throat` | Sore throat | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `vaginal_dryness` | Vaginal dryness | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `vomiting` | Vomiting | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |
| `wheezing` | Wheezing | `categories` | `unspecified`, `notPresent`, `mild`, `moderate`, `severe` | 17+ |

## Cycle and reproductive health (sensitive)

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `menstrual_flow` | Menstruation | `categories` | `unspecified`, `light`, `medium`, `heavy`, `none` | 17+ |
| `intermenstrual_bleeding` | Spotting | `categories` | `event` | 17+ |
| `persistent_intermenstrual_bleeding` | Persistent spotting | `categories` | `event` | 17+ |
| `irregular_menstrual_cycles` | Irregular cycles | `categories` | `event` | 17+ |
| `infrequent_menstrual_cycles` | Infrequent periods | `categories` | `event` | 17+ |
| `prolonged_menstrual_periods` | Prolonged periods | `categories` | `event` | 17+ |
| `basal_body_temperature` | Basal body temperature | `metrics` | `degC` | 17+ |
| `cervical_mucus_quality` | Cervical mucus quality | `categories` | `dry`, `sticky`, `creamy`, `watery`, `eggWhite` | 17+ |
| `ovulation_test_result` | Ovulation test | `categories` | `negative`, `luteinizingHormoneSurge`, `indeterminate`, `estrogenSurge` | 17+ |
| `progesterone_test_result` | Progesterone test | `categories` | `negative`, `positive`, `indeterminate` | 17+ |
| `pregnancy_test_result` | Pregnancy test | `categories` | `negative`, `positive`, `indeterminate` | 17+ |
| `pregnancy` | Pregnancy | `categories` | `event` | 17+ |
| `bleeding_during_pregnancy` | Bleeding during pregnancy | `categories` | `unspecified`, `light`, `medium`, `heavy`, `none` | 18+ |
| `bleeding_after_pregnancy` | Bleeding after pregnancy | `categories` | `unspecified`, `light`, `medium`, `heavy`, `none` | 18+ |
| `lactation` | Lactation | `categories` | `event` | 17+ |
| `contraceptive` | Contraceptives | `categories` | `unspecified`, `implant`, `injection`, `intrauterineDevice`, `intravaginalRing`, `oral`, `patch` | 17+ |
| `sexual_activity` | Sexual activity | `categories` | `event` | 17+ |
| `menopausal_state` | Menopausal state | `categories` | `menopause`, `perimenopause`, `none` | 27+ |
| `bleeding_after_menopause` | Bleeding after menopause | `categories` | `unspecified`, `light`, `medium`, `heavy`, `none` | 27+ |

## Mental wellbeing (sensitive)

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `state_of_mind` | State of mind | `stateOfMind` | see README | 18+ |
| `gad7` | Anxiety questionnaire (GAD-7) | `assessments` | see README | 18+ |
| `phq9` | Depression questionnaire (PHQ-9) | `assessments` | see README | 18+ |

## Medications and prescriptions (sensitive)

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `medication_dose` | Medication doses | `medicationDoses` | see README | 26+ |
| `vision_prescription` | Vision prescriptions | `visionPrescriptions` | see README | 17+ |

## Profile (sensitive)

| Name | Data | Where | Units or values | iOS |
| --- | --- | --- | --- | --- |
| `date_of_birth` | Date of birth | `characteristics` | see README | 17+ |
| `biological_sex` | Sex | `characteristics` | see README | 17+ |
| `reference_sex` | Reference sex | `characteristics` | see README | 27.3+ |
| `blood_type` | Blood type | `characteristics` | see README | 17+ |
| `fitzpatrick_skin_type` | Skin type | `characteristics` | see README | 17+ |
| `wheelchair_use` | Wheelchair use | `characteristics` | see README | 17+ |
| `activity_move_mode` | Move mode | `characteristics` | see README | 17+ |

## Not exported, and why

| What | Why |
| --- | --- |
| Clinical records (FHIR), verifiable health records | They need Apple's separate Clinical Health Records capability and a review of their own. |
| CDA documents | Old hospital documents, not measurements, with their own per-document permission. |
| Series inside one sample (say, the second-by-second values behind a condensed heart rate sample) | The sample arrives as one value, which is how HealthKit hands it to apps. |
| Hardware serial numbers, UDIs and signatures in metadata | They identify your device and say nothing about your health. |
| Scores that Apple's apps only show (say, sleep score or training load) | HealthKit has no identifier for them, so no app can read them. |
| Notes, photos and medical ID | HealthKit doesn't offer them to apps. |
