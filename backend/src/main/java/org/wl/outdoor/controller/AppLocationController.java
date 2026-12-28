package org.wl.outdoor.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.wl.outdoor.common.Result;
import org.wl.outdoor.service.LocationInfoService;
import org.wl.outdoor.vo.LocationInfoVO;

@RestController
@RequestMapping("/app/location")
public class AppLocationController {
    private final LocationInfoService locationInfoService;

    public AppLocationController(LocationInfoService locationInfoService) {
        this.locationInfoService = locationInfoService;
    }

    /**
     * 根据经纬度返回当前定位地址、实时天气和风险提醒（首页展示用，无需登录）。
     */
    @GetMapping("/info")
    public Result<LocationInfoVO> info(
            @RequestParam Double latitude,
            @RequestParam Double longitude
    ) {
        return Result.success(locationInfoService.getInfo(latitude, longitude));
    }
}
