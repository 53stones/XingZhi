package org.wl.outdoor.vo;

import lombok.Data;

import java.math.BigDecimal;
import java.time.LocalDateTime;

@Data
public class HelpEventVO {
    private Long id;

    private Integer helpMode;

    private String helpModeName;

    private String helpType;

    private String description;

    private Integer emergencyLevel;

    private String emergencyLevelName;

    private String notifyColor;

    private Long requesterId;

    private String requesterName;

    private String requesterAvatar;

    private Long responderId;

    private String responderName;

    private Integer status;

    private String statusName;

    private BigDecimal latitude;

    private BigDecimal longitude;

    private Double distanceKm;

    private LocalDateTime createTime;
}
