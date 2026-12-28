package org.wl.outdoor.vo;

import lombok.Data;

@Data
public class LocationInfoVO {
    private Double latitude;

    private Double longitude;

    /** 解析出的中文地址，例如：四川省成都市武侯区锦悦西路1037号 */
    private String address;

    /** 更详细的位置描述，例如：在成都联合产权交易所附近，在天府大道北段辅路旁边 */
    private String addressDetail;

    private Boolean addressAvailable;

    /** 海拔（米），来自天气接口地形数据 */
    private Double elevation;

    private Boolean weatherAvailable;

    private Double temperature;

    private Double apparentTemperature;

    private Integer humidity;

    private Integer weatherCode;

    /** 天气中文描述：晴 / 多云 / 小雨 / 雷阵雨 ... */
    private String weatherText;

    /** 天气图标分类：sunny / partly_cloudy / cloudy / overcast / fog / rain / snow / thunder */
    private String weatherIcon;

    private Double windSpeed;

    private Double windGusts;

    private Double precipitation;

    private Double tempMax;

    private Double tempMin;

    private String updatedAt;

    /** low / medium / high */
    private String riskLevel;

    /** 低风险 / 中等风险 / 高风险 */
    private String riskTitle;

    /** 简短提醒，例如：高海拔 · 防高反 */
    private String riskSubtitle;

    /** 详细风险建议 */
    private String riskAdvice;
}
