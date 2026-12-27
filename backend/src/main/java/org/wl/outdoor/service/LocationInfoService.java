package org.wl.outdoor.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.util.StringUtils;
import org.springframework.web.client.RestTemplate;
import org.wl.outdoor.vo.LocationInfoVO;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

/**
 * 根据经纬度获取定位地址（BigDataCloud 反向地理编码）、实时天气（Open-Meteo）并生成风险提醒。
 * 两个接口均无需 API Key，结果按约 1 公里网格缓存 10 分钟。
 */
@Slf4j
@Service
public class LocationInfoService {
    private static final String AMAP_REGE0_URL =
            "https://www.amap.com/service/regeo?longitude=%.6f&latitude=%.6f";
    private static final String ADDRESS_URL =
            "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=%.5f&longitude=%.5f&localityLanguage=zh";
    private static final String WEATHER_URL =
            "https://api.open-meteo.com/v1/forecast?latitude=%.5f&longitude=%.5f"
                    + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation,rain,showers,snowfall,weather_code,cloud_cover,wind_speed_10m,wind_gusts_10m"
                    + "&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max"
                    + "&timezone=auto&forecast_days=1";
    private static final long CACHE_TTL_MS = 10 * 60 * 1000L;
    private static final double SIGUNIANG_LAT = 31.0621;
    private static final double SIGUNIANG_LNG = 102.8858;
    private static final String SIGUNIANG_ADDRESS = "四川省阿坝藏族羌族自治州小金县四姑娘山镇";

    private final ObjectMapper objectMapper;
    private final RestTemplate restTemplate = createRestTemplate();
    private final Map<String, CacheEntry> cache = new ConcurrentHashMap<>();

    public LocationInfoService(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    private static RestTemplate createRestTemplate() {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(3500);
        factory.setReadTimeout(6500);
        return new RestTemplate(factory);
    }

    public LocationInfoVO getInfo(Double latitude, Double longitude) {
        if (latitude == null || longitude == null || !Double.isFinite(latitude) || !Double.isFinite(longitude)
                || latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
            throw new RuntimeException("经纬度不合法");
        }
        String key = String.format(Locale.ROOT, "%.2f,%.2f", latitude, longitude);
        long now = System.currentTimeMillis();
        CacheEntry cached = cache.get(key);
        if (cached != null && cached.expireAt > now) {
            cached.info.setLatitude(latitude);
            cached.info.setLongitude(longitude);
            return cached.info;
        }

        LocationInfoVO vo = new LocationInfoVO();
        vo.setLatitude(latitude);
        vo.setLongitude(longitude);

        AddressResult addressResult = fetchAddress(latitude, longitude);
        vo.setAddress(addressResult.address);
        vo.setAddressDetail(addressResult.detail);
        vo.setAddressAvailable(addressResult.available);

        WeatherInfo weather = fetchWeather(latitude, longitude);
        if (weather != null) {
            vo.setWeatherAvailable(true);
            vo.setElevation(weather.elevation);
            vo.setTemperature(weather.temperature);
            vo.setApparentTemperature(weather.apparentTemperature);
            vo.setHumidity(weather.humidity);
            vo.setWeatherCode(weather.weatherCode);
            vo.setWindSpeed(weather.windSpeed);
            vo.setWindGusts(weather.windGusts);
            vo.setPrecipitation(weather.precipitation);
            vo.setTempMax(weather.tempMax);
            vo.setTempMin(weather.tempMin);
            vo.setUpdatedAt(weather.updatedAt);
            String[] textAndIcon = weatherTextAndIcon(weather.weatherCode == null ? 2 : weather.weatherCode);
            vo.setWeatherText(textAndIcon[0]);
            vo.setWeatherIcon(textAndIcon[1]);
        } else {
            vo.setWeatherAvailable(false);
            vo.setWeatherText("天气暂不可用");
            vo.setWeatherIcon("unknown");
        }

        Risk risk = computeRisk(weather);
        vo.setRiskLevel(risk.level);
        vo.setRiskTitle(risk.title);
        vo.setRiskSubtitle(risk.subtitle);
        vo.setRiskAdvice(risk.advice);

        if (cache.size() > 500) {
            cache.clear();
        }
        cache.put(key, new CacheEntry(vo, now + CACHE_TTL_MS));
        return vo;
    }

    /* ======================== 地址解析 ======================== */

    private AddressResult fetchAddress(double latitude, double longitude) {
        boolean nearSiguniang = distanceKm(latitude, longitude, SIGUNIANG_LAT, SIGUNIANG_LNG) <= 20;
        // 优先使用高德网页反向地理编码：可拿到区县 + 最近道路 + 门牌号 + 周边地标描述
        AddressResult amapResult = fetchAmapAddress(latitude, longitude, nearSiguniang);
        if (amapResult != null) {
            return amapResult;
        }
        // 备用：BigDataCloud 行政区划（省/市/区县）
        try {
            String url = String.format(Locale.ROOT, ADDRESS_URL, latitude, longitude);
            HttpHeaders headers = new HttpHeaders();
            headers.set(HttpHeaders.USER_AGENT, "XingZhiOutdoor/1.0");
            headers.setAccept(List.of(MediaType.APPLICATION_JSON));
            ResponseEntity<String> response = restTemplate.exchange(url, HttpMethod.GET, new HttpEntity<>(headers), String.class);
            if (response.getBody() != null) {
                JsonNode root = objectMapper.readTree(response.getBody());
                List<String> parts = new ArrayList<>();
                appendPart(parts, root.path("principalSubdivision").asText(""));
                appendPart(parts, root.path("city").asText(""));
                appendPart(parts, root.path("locality").asText(""));
                if (nearSiguniang) {
                    appendPart(parts, "四姑娘山镇");
                }
                String address = normalizeAddress(String.join("", parts));
                if (StringUtils.hasText(address)) {
                    return new AddressResult(address, "", true);
                }
            }
        } catch (Exception e) {
            log.warn("备用反向地理编码失败({}, {}): {}", latitude, longitude, e.getMessage());
        }
        if (nearSiguniang) {
            return new AddressResult(SIGUNIANG_ADDRESS, "", true);
        }
        return new AddressResult("", "", false);
    }

    private AddressResult fetchAmapAddress(double latitude, double longitude, boolean nearSiguniang) {
        try {
            // 高德坐标体系为 GCJ-02，需要先把手机 GPS 的 WGS84 坐标纠偏
            double[] gcj = wgs84ToGcj02(latitude, longitude);
            String url = String.format(Locale.ROOT, AMAP_REGE0_URL, gcj[1], gcj[0]);
            HttpHeaders headers = new HttpHeaders();
            headers.set(HttpHeaders.USER_AGENT, "Mozilla/5.0 (Windows NT 10.0; Win64; x64) XingZhiOutdoor/1.0");
            headers.setAccept(List.of(MediaType.APPLICATION_JSON));
            headers.set(HttpHeaders.REFERER, "https://www.amap.com/");
            ResponseEntity<String> response = restTemplate.exchange(url, HttpMethod.GET, new HttpEntity<>(headers), String.class);
            if (response.getBody() == null) {
                return null;
            }
            JsonNode root = objectMapper.readTree(response.getBody());
            JsonNode data = root.path("data");
            if (!"1".equals(data.path("code").asText()) || !"true".equalsIgnoreCase(data.path("result").asText())) {
                return null;
            }
            List<String> parts = new ArrayList<>();
            appendPart(parts, data.path("province").asText(""));
            appendPart(parts, data.path("city").asText(""));
            appendPart(parts, data.path("district").asText(""));
            if (nearSiguniang) {
                appendPart(parts, "四姑娘山镇");
            }
            String main = normalizeAddress(String.join("", parts));
            if (!StringUtils.hasText(main)) {
                return null;
            }
            String road = "";
            JsonNode roadList = data.path("road_list");
            if (roadList.isArray()) {
                for (JsonNode roadNode : roadList) {
                    String name = roadNode.path("name").asText("");
                    if (StringUtils.hasText(name)) {
                        road = name.trim();
                        break;
                    }
                }
            }
            String houseNumber = data.path("hn").asText("").trim();
            if (StringUtils.hasText(road)) {
                main += normalizeAddress(road);
            }
            if (StringUtils.hasText(houseNumber) && !"-".equals(houseNumber)) {
                main += houseNumber;
            }
            String detail = data.path("pos").asText("").trim();
            if ("null".equalsIgnoreCase(detail)) {
                detail = "";
            }
            detail = detail.replace(", ", "，").replace(",", "，");
            return new AddressResult(main, detail, true);
        } catch (Exception e) {
            log.warn("高德反向地理编码失败({}, {}): {}", latitude, longitude, e.getMessage());
            return null;
        }
    }

    /** WGS84（手机 GPS）转 GCJ-02（高德坐标） */
    private static double[] wgs84ToGcj02(double lat, double lng) {
        final double a = 6378245.0;
        final double ee = 0.00669342162296594323;
        if (lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271) {
            return new double[]{lat, lng};
        }
        double dLat = transformLat(lng - 105.0, lat - 35.0);
        double dLng = transformLng(lng - 105.0, lat - 35.0);
        double radLat = lat / 180.0 * Math.PI;
        double magic = Math.sin(radLat);
        magic = 1 - ee * magic * magic;
        double sqrtMagic = Math.sqrt(magic);
        double newLat = lat + (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * Math.PI);
        double newLng = lng + (dLng * 180.0) / (a / sqrtMagic * Math.cos(radLat) * Math.PI);
        return new double[]{newLat, newLng};
    }

    private static double transformLat(double x, double y) {
        double ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * Math.sqrt(Math.abs(x));
        ret += (20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0 / 3.0;
        ret += (20.0 * Math.sin(y * Math.PI) + 40.0 * Math.sin(y / 3.0 * Math.PI)) * 2.0 / 3.0;
        ret += (160.0 * Math.sin(y / 12.0 * Math.PI) + 320 * Math.sin(y * Math.PI / 30.0)) * 2.0 / 3.0;
        return ret;
    }

    private static double transformLng(double x, double y) {
        double ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * Math.sqrt(Math.abs(x));
        ret += (20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0 / 3.0;
        ret += (20.0 * Math.sin(x * Math.PI) + 40.0 * Math.sin(x / 3.0 * Math.PI)) * 2.0 / 3.0;
        ret += (150.0 * Math.sin(x / 12.0 * Math.PI) + 300.0 * Math.sin(x / 30.0 * Math.PI)) * 2.0 / 3.0;
        return ret;
    }

    private static void appendPart(List<String> parts, String raw) {
        if (!StringUtils.hasText(raw)) {
            return;
        }
        String part = raw.trim();
        for (String existing : parts) {
            if (existing.equals(part) || existing.contains(part) || part.contains(existing)) {
                return;
            }
        }
        parts.add(part);
    }

    private static String normalizeAddress(String raw) {
        return raw.replace("壩", "坝")
                .replace("縣", "县")
                .replace("區", "区")
                .replace("鎮", "镇")
                .replace("鄉", "乡")
                .replace("臺", "台")
                .replace("東", "东")
                .replace("陽", "阳")
                .replace("門", "门")
                .replace("龍", "龙")
                .replace("灣", "湾")
                .replace("岡", "冈")
                .replace("廣", "广")
                .replace("寧", "宁")
                .replace("遼", "辽")
                .replace("陝", "陕")
                .replace("貴", "贵")
                .replace("雲", "云")
                .replace("內", "内")
                .trim();
    }

    /* ======================== 天气获取 ======================== */

    private WeatherInfo fetchWeather(double latitude, double longitude) {
        try {
            String url = String.format(Locale.ROOT, WEATHER_URL, latitude, longitude);
            HttpHeaders headers = new HttpHeaders();
            headers.set(HttpHeaders.USER_AGENT, "XingZhiOutdoor/1.0");
            headers.setAccept(List.of(MediaType.APPLICATION_JSON));
            ResponseEntity<String> response = restTemplate.exchange(url, HttpMethod.GET, new HttpEntity<>(headers), String.class);
            if (response.getBody() == null) {
                return null;
            }
            JsonNode root = objectMapper.readTree(response.getBody());
            JsonNode current = root.path("current");
            if (!current.isObject() || current.path("temperature_2m").isMissingNode() || current.path("temperature_2m").isNull()) {
                return null;
            }
            WeatherInfo info = new WeatherInfo();
            info.elevation = asDouble(root.path("elevation"));
            info.temperature = asDouble(current.path("temperature_2m"));
            info.apparentTemperature = asDouble(current.path("apparent_temperature"));
            info.humidity = asInt(current.path("relative_humidity_2m"));
            info.weatherCode = asInt(current.path("weather_code"));
            info.windSpeed = asDouble(current.path("wind_speed_10m"));
            info.windGusts = asDouble(current.path("wind_gusts_10m"));
            info.precipitation = asDouble(current.path("precipitation"));
            info.snowfall = asDouble(current.path("snowfall"));
            info.updatedAt = current.path("time").asText("");
            JsonNode daily = root.path("daily");
            info.tempMax = firstDouble(daily.path("temperature_2m_max"));
            info.tempMin = firstDouble(daily.path("temperature_2m_min"));
            return info;
        } catch (Exception e) {
            log.warn("获取天气失败({}, {}): {}", latitude, longitude, e.getMessage());
            return null;
        }
    }

    private static Double asDouble(JsonNode node) {
        return node != null && node.isNumber() ? node.asDouble() : null;
    }

    private static Integer asInt(JsonNode node) {
        return node != null && node.isNumber() ? node.asInt() : null;
    }

    private static Double firstDouble(JsonNode arrayNode) {
        if (arrayNode != null && arrayNode.isArray() && !arrayNode.isEmpty()) {
            return asDouble(arrayNode.get(0));
        }
        return null;
    }

    private static String[] weatherTextAndIcon(int code) {
        return switch (code) {
            case 0 -> new String[]{"晴", "sunny"};
            case 1 -> new String[]{"晴间多云", "partly_cloudy"};
            case 2 -> new String[]{"多云", "cloudy"};
            case 3 -> new String[]{"阴", "overcast"};
            case 45, 48 -> new String[]{"雾", "fog"};
            case 51, 53, 55 -> new String[]{"毛毛雨", "rain"};
            case 56, 57 -> new String[]{"冻毛毛雨", "rain"};
            case 61 -> new String[]{"小雨", "rain"};
            case 63 -> new String[]{"中雨", "rain"};
            case 65 -> new String[]{"大雨", "rain"};
            case 66, 67 -> new String[]{"冻雨", "rain"};
            case 71 -> new String[]{"小雪", "snow"};
            case 73 -> new String[]{"中雪", "snow"};
            case 75 -> new String[]{"大雪", "snow"};
            case 77 -> new String[]{"米雪", "snow"};
            case 80 -> new String[]{"小阵雨", "rain"};
            case 81 -> new String[]{"阵雨", "rain"};
            case 82 -> new String[]{"强阵雨", "rain"};
            case 85 -> new String[]{"小阵雪", "snow"};
            case 86 -> new String[]{"大阵雪", "snow"};
            case 95 -> new String[]{"雷阵雨", "thunder"};
            case 96, 99 -> new String[]{"雷暴冰雹", "thunder"};
            default -> new String[]{"多云", "cloudy"};
        };
    }

    /* ======================== 风险提醒 ======================== */

    private Risk computeRisk(WeatherInfo w) {
        if (w == null) {
            return new Risk("medium", "风险未知", "留意现场环境",
                    "暂未获取到当地天气，请留意现场天气变化和周围环境，注意安全。");
        }
        int code = w.weatherCode == null ? 2 : w.weatherCode;
        double temp = orDefault(w.temperature, 15);
        double apparent = orDefault(w.apparentTemperature, temp);
        double precip = orDefault(w.precipitation, 0);
        double snow = orDefault(w.snowfall, 0);
        double gust = orDefault(w.windGusts, orDefault(w.windSpeed, 0));
        double tmax = orDefault(w.tempMax, temp);
        double tmin = orDefault(w.tempMin, temp);
        double elevation = orDefault(w.elevation, 0);

        List<Candidate> candidates = new ArrayList<>();
        // ===== 高风险 =====
        if (code >= 95) {
            addCandidate(candidates, 2, "雷暴 · 勿户外活动",
                    "当地有雷暴天气，请远离山顶、水边和空旷地带，避免户外活动。");
        }
        if (code == 65 || code == 67 || code == 82 || precip >= 8.0) {
            addCandidate(candidates, 2, "强降雨 · 防山洪",
                    "当地有强降雨，警惕山洪、滑坡和泥石流，避免进入河谷和陡坡区域。");
        }
        if (code == 75 || code == 77 || code == 85 || code == 86 || snow >= 2.0) {
            addCandidate(candidates, 2, "强降雪 · 防滑保暖",
                    "当地有较强降雪，道路易结冰，注意防滑保暖并谨慎安排出行。");
        }
        if (gust >= 50) {
            addCandidate(candidates, 2, "大风 · 注意防风",
                    "当地阵风较大，避免在陡坡、广告牌和枯树下停留，注意防风。");
        }
        if (tmax >= 35 || temp >= 33) {
            addCandidate(candidates, 2, "高温 · 防暑补水",
                    "当地气温较高，避免正午长时间户外活动，及时补水防暑。");
        }
        if (temp <= -10 || apparent <= -15 || tmin <= -15) {
            addCandidate(candidates, 2, "严寒 · 防寒防冻",
                    "当地气温很低，注意防寒防冻，避免长时间暴露在户外。");
        }
        // ===== 中等风险 =====
        if ((code >= 51 && code <= 63) || code == 80 || code == 81 || precip > 0.1) {
            addCandidate(candidates, 1, "有雨 · 路面湿滑",
                    "当地有降雨，山路湿滑，请穿防滑鞋并携带雨具。");
        }
        if ((code >= 71 && code <= 73) || snow > 0.05) {
            addCandidate(candidates, 1, "降雪 · 防滑保暖",
                    "当地有降雪，注意路面湿滑和低温，做好防寒防滑措施。");
        }
        if (code == 45 || code == 48) {
            addCandidate(candidates, 1, "大雾 · 注意能见度",
                    "当地有大雾，能见度较低，注意辨别方向和交通安全。");
        }
        if (gust >= 35) {
            addCandidate(candidates, 1, "大风 · 注意防风",
                    "当地风力较大，注意固定装备，避免靠近危险边坡。");
        }
        if (temp >= 30 || tmax >= 33) {
            addCandidate(candidates, 1, "高温 · 防暑补水",
                    "当地气温偏高，注意防晒补水，避免长时间暴晒。");
        }
        if (elevation >= 3000) {
            addCandidate(candidates, 1, "高海拔 · 防高反",
                    "当地海拔较高（约 " + Math.round(elevation) + " 米），注意缓慢适应、避免剧烈运动，谨防高原反应。");
        }
        if (temp <= 0 || apparent <= -5 || tmin <= -5) {
            addCandidate(candidates, 1, "低温 · 防寒防冻",
                    "当地气温较低，注意添衣保暖，谨防失温。");
        }

        if (candidates.isEmpty()) {
            return new Risk("low", "低风险", "天气平稳 · 适合户外",
                    "当地天气较为平稳，适合户外活动，仍请关注天气变化并做好准备。");
        }
        int maxSeverity = candidates.stream().mapToInt(c -> c.severity).max().orElse(1);
        List<Candidate> top = candidates.stream().filter(c -> c.severity == maxSeverity).toList();
        String subtitle = top.get(0).subtitle;
        String advice = top.stream()
                .map(c -> c.advice.replaceAll("。$", ""))
                .distinct()
                .collect(Collectors.joining("；")) + "。";
        return new Risk(
                maxSeverity >= 2 ? "high" : "medium",
                maxSeverity >= 2 ? "高风险" : "中等风险",
                subtitle,
                advice
        );
    }

    private static void addCandidate(List<Candidate> candidates, int severity, String subtitle, String advice) {
        if (candidates.stream().noneMatch(c -> c.subtitle.equals(subtitle))) {
            candidates.add(new Candidate(severity, subtitle, advice));
        }
    }

    private static double orDefault(Double value, double fallback) {
        return value == null || !Double.isFinite(value) ? fallback : value;
    }

    private static double distanceKm(double lat1, double lon1, double lat2, double lon2) {
        double radiansPerDegree = Math.PI / 180;
        double dLat = (lat2 - lat1) * radiansPerDegree;
        double dLon = (lon2 - lon1) * radiansPerDegree;
        double a = Math.sin(dLat / 2) * Math.sin(dLat / 2)
                + Math.cos(lat1 * radiansPerDegree) * Math.cos(lat2 * radiansPerDegree)
                * Math.sin(dLon / 2) * Math.sin(dLon / 2);
        double c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
        return 6371 * c;
    }

    private record CacheEntry(LocationInfoVO info, long expireAt) {
    }

    private record AddressResult(String address, String detail, boolean available) {
    }

    private static final class WeatherInfo {
        Double elevation;
        Double temperature;
        Double apparentTemperature;
        Integer humidity;
        Integer weatherCode;
        Double windSpeed;
        Double windGusts;
        Double precipitation;
        Double snowfall;
        Double tempMax;
        Double tempMin;
        String updatedAt;
    }

    private record Candidate(int severity, String subtitle, String advice) {
    }

    private record Risk(String level, String title, String subtitle, String advice) {
    }
}
