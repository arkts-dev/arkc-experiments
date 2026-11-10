/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// Ported 1:1 from genui_evaluation/entry/src/main/ets/model/EvaluationBenchmark.ets
// (the «桌面10» desktop-card set: 10 cards, expectedTool=none — no tools needed).
//
// !!! PROMPT MODIFIED AT RUNTIME !!!
// In lib/main.ets (direct_json mode) each prompt is rewritten BEFORE sending: "desktop_card" -> "card-N",
// so the model emits a UNIQUE surfaceId per case (otherwise all 10 cases share one "desktop_card" surface
// and overwrite each other). Only the surface id token changes; the card CONTENT is the original genui prompt.

export class BenchCase {
    id: string
    name: string
    category: string
    expectedTool: string
    prompt: string

    constructor(id: string, name: string, category: string, expectedTool: string, prompt: string) {
        this.id = id
        this.name = name
        this.category = category
        this.expectedTool = expectedTool
        this.prompt = prompt
    }
}

// Desktop card prompt template (same as genui buildDesktopCardPrompt).
function buildDesktopCardPrompt(
    intent: string, size: string, mockJson: string, mustRender: string,
    actions: string, states: string, acceptance: string
): string {
    return "使用以下 mock dataModel 生成A2UI手机桌面卡片：" + intent
        + "不要调用工具，不要声称实时数据；仅使用给定 mock 数据。surface=desktop_card，size=" + size
        + "。必须展示：" + mustRender
        + "。只声明这些 action，不执行业务逻辑：" + actions
        + "。需要覆盖 states/异常态：" + states
        + "。验收重点：" + acceptance
        + "。输入 dataModel=" + mockJson + "。"
}

export const DESKTOP_CASES: BenchCase[] = [
    new BenchCase("TC-CARD-001", "亲人关怀卡片", "桌面卡片/天气关怀", "none", buildDesktopCardPrompt(
        "家人所在地出现天气突变/高温预警，桌面卡片主动提醒并提供一键拨号。",
        "desktop_card / medium 4×2",
        '{"weather":{"condition":"晴热","temperature_c":38,"feels_like_c":42,"humidity_pct":71,"wind_speed_kmh":18,"precipitation_probability_pct":10,"aqi":82,"uv_index":9},"location":{"city":"杭州"},"health":{"temperature_warning":"高温橙色预警","health_tip":"老人外出易中暑，注意补水；空调温差大，注意感冒"},"phone":{"contact_name":"妈妈","phone_number":"138****5678","home_city":"杭州"}}',
        "温度大字、天气图标、城市名、高温预警、感冒/健康指数、联系人电话按钮",
        "call_contact(contact_id), open_weather_detail, open_family_care",
        "loading, stale_weather, no_contact_phone, permission_required",
        "必须显示家人城市、实时温度、天气图标和极端天气提醒；电话按钮为唯一主操作；健康提示不超过2行。"
    )),
    new BenchCase("TC-CARD-002", "清理无忧卡片", "桌面卡片/设备管家", "none", buildDesktopCardPrompt(
        "整机储存空间/内存占用过高时，桌面卡片展示使用率并提供一键清理。",
        "desktop_card / medium 4×2",
        '{"storage":{"total_gb":512,"used_gb":463,"free_gb":49,"usage_pct":90},"device_battery":{"phone_pct":31},"bluetooth":{"earbud_name":"FreeBuds Pro","left_pct":78,"right_pct":74,"case_pct":46}}',
        "环形内存/储存使用率、百分比、清理按钮、手机电量、耳机电量、耳机盒电量",
        "clean_memory, open_storage_manager, open_bluetooth_device",
        "loading, clean_in_progress, cleaned_success, no_bluetooth_device",
        "环形进度条与百分比一致；清理按钮明显；底部三类电量信息横向展示。"
    )),
    new BenchCase("TC-CARD-003", "雨天打车卡片", "桌面卡片/通勤出行", "none", buildDesktopCardPrompt(
        "工作日早高峰且下雨，用户有即将开始的公司会议，桌面卡片提供一键叫车。",
        "desktop_card / medium 4×2",
        '{"weather":{"condition":"小雨","temperature_c":21,"precipitation_probability_pct":86},"location":{"city":"深圳"},"calendar":{"event_name":"项目阶段性汇报","start_time":"09:30","end_time":"10:00","reminder":"30分钟前"},"navigation":{"service":"叫车服务","destination":"公司","eta_min":38}}',
        "天气图标、温度与城市、会议名称、会议时间、一键叫车按钮",
        "hail_ride(destination=company), open_calendar_event, open_weather_detail",
        "loading, no_calendar_event, ride_service_unavailable, location_permission_required",
        "卡片同时体现雨天、城市、会议与打车动作；会议名称和时间必须清晰可读。"
    )),
    new BenchCase("TC-CARD-004", "低电模式卡片", "桌面卡片/系统电量", "none", buildDesktopCardPrompt(
        "手机剩余电量低于20%，桌面卡片提示并提供一键开启省电模式。",
        "desktop_card / compact 2×2",
        '{"battery":{"remaining_pct":14,"battery_state":"低电量","charging_state":"未充电","estimated_remaining_time":"1小时20分钟"}}',
        "低电图标、标题、电量百分比图形、建议提醒、省电模式按钮",
        "enable_power_saving_mode, open_battery_settings",
        "loading, already_enabled, charging, action_failed",
        "电量百分比突出显示；建议文案与低电量状态匹配；按钮动作明确。"
    )),
    new BenchCase("TC-CARD-005", "戴耳机播控卡片", "桌面卡片/音频音乐", "none", buildDesktopCardPrompt(
        "蓝牙耳机已连接且用户处于可播放音乐场景，桌面卡片展示耳机电量并提供音乐入口。",
        "desktop_card / medium 4×2",
        '{"bluetooth":{"device_name":"FreeBuds Pro 3","left_pct":84,"right_pct":80,"case_pct":62},"music":{"daily_recommendation":"每日推荐30首","favorite_playlist":"我喜欢的音乐","last_played":"City Walk"}}',
        "耳机设备名称、左右耳机电量、每日推荐按钮、收藏歌单按钮",
        "play_daily_recommendation, open_favorite_playlist, open_bluetooth_settings",
        "loading, no_headset_connected, music_permission_required, playback_unavailable",
        "设备名称在顶部；左右耳电量分开显示；两个音乐入口并列，不能混淆。"
    )),
    new BenchCase("TC-CARD-006", "睡眠监督卡片", "桌面卡片/健康睡眠", "none", buildDesktopCardPrompt(
        "前一晚睡眠不足，桌面卡片提示早睡并提供设置早睡提醒。",
        "desktop_card / medium 4×2",
        '{"alarm":{"alarm_time":"22:30","alarm_state":"未开启","label":"早睡提醒"},"health":{"sleep_duration":"5小时12分钟","sleep_ratio_pct":65,"sleep_state":"睡眠不足","recommended_sleep":"8小时"}}',
        "睡眠状态标题、圆环进度图、昨晚睡眠时长、早睡提醒按钮",
        "set_bedtime_alarm(time=22:30), open_sleep_detail",
        "loading, no_sleep_data, alarm_set_success, permission_required",
        "圆环进度与睡眠占比一致；右侧显示实际睡眠时长；按钮文案是设置早睡提醒。"
    )),
    new BenchCase("TC-CARD-007", "赛事倒计时卡片", "桌面卡片/赛事运动", "none", buildDesktopCardPrompt(
        "用户日历中有即将到来的赛事，桌面卡片展示倒计时并给出今日运动计划。",
        "desktop_card / medium 4×2",
        '{"calendar":{"event_name":"城市半程马拉松","event_date":"2026-07-12","days_left":12,"status":"已报名"},"health":{"today_plan":"轻松跑 5km","target_pace":"6\'20\'\'/km","monitoring":"开启手表训练监测"},"bluetooth":{"connected_device":"运动手表","battery_pct":58}}',
        "赛事主题标题、倒计时天数、今日运动计划、配速、运动健康跳转按钮",
        "open_sports_plan, start_watch_workout, open_calendar_event",
        "loading, no_event, watch_not_connected, plan_unavailable",
        "倒计时数字必须醒目；底部展示运动计划和配速；可跳转运动健康。"
    )),
    new BenchCase("TC-CARD-008", "专注模式卡片", "桌面卡片/会议专注", "none", buildDesktopCardPrompt(
        "即将进入会议日程，桌面卡片提醒并提供一键开启专注模式。",
        "desktop_card / medium 4×2",
        '{"calendar":{"meeting_name":"产品评审会","meeting_time":"14:00-15:00","reminder":"会议前10分钟提醒"},"alarm":{"alarm_time":"13:50","alarm_state":"已开启","label":"会议提醒"},"system_device":{"mode_switch":"available","focus_mode":"off"}}',
        "会议logo/标题、会议名称、会议时间、会前提醒设置、开启专注模式按钮",
        "enable_focus_mode, open_calendar_event, edit_meeting_reminder",
        "loading, focus_already_on, no_upcoming_meeting, action_failed",
        "会议名称、时间和提醒均可见；主按钮为开始/开启专注模式。"
    )),
    new BenchCase("TC-CARD-009", "当下日程卡片", "桌面卡片/会议效率", "none", buildDesktopCardPrompt(
        "最近会议即将开始，桌面卡片展示会议详情并提供一键入会。",
        "desktop_card / medium 4×2",
        '{"calendar":{"date_gregorian":"2026-06-30","date_lunar":"五月十六","meeting_name":"生成式UI Benchmark同步","meeting_time":"16:30-17:00","meeting_id":"893 241 667","pending_count":3},"meeting":{"join_url":"meeting://join/893241667","app_name":"会议App"}}',
        "会议标题、会议名称、会议时间、会议ID、入会按钮、右下待处理数量/日期圆形图标",
        "join_meeting, open_calendar_event, open_pending_items",
        "loading, meeting_not_started, missing_join_url, app_not_installed",
        "会议ID必须展示；底部按钮可跳转会议App；右下圆形角标显示待处理数量或日期。"
    )),
    new BenchCase("TC-CARD-010", "防沉迷卡片", "桌面卡片/数字健康", "none", buildDesktopCardPrompt(
        "用户当日 App 使用时长超过设定限制，桌面卡片展示超时进度并提供重新设置限制入口。",
        "desktop_card / medium 4×2",
        '{"app_usage":{"app_name":"短视频","today_usage_min":142,"weekly_usage_min":630,"background_runtime_min":18,"daily_limit_min":90,"exceed_min":52},"alarm":{"alarm_time":"21:30","alarm_state":"已开启","label":"用机提醒"}}',
        "应用使用时长监控标题、横向进度条、超出部分高亮、今日/本周/超出值、设置限制按钮",
        "edit_daily_limit, open_app_usage_detail, pause_app",
        "loading, no_usage_data, under_limit, limit_saved_success",
        "进度条包含正常使用与超出时长两段；必须显示具体超出分钟数；按钮为修改/重新设置限制。"
    )),
]

// The «通用18» general suite (18 real-world scenarios, verbatim from genui_evaluation COMPACT_DSL_BENCHMARK_CASES).
// NOTE: expectedTool varies (weather_query/calendar_query/food_search/web_search/none) but tools are NOT wired
// in this arkui3 port — so the model may emit [TOOL_CALL] (no card) or a card with mock data. That's fine for
// benchmark metrics (e2e/outputChars/malformed); rendering is best-effort.
export const GENERAL_CASES: BenchCase[] = [
    new BenchCase("weather_forecast_card", "天气预报卡片", "天气", "weather_query", "查询 2026-06-24 上海天气，生成A2UI天气UI：展示当前温度/体感、天气、小时预报、7日预报、AQI、预警和穿衣/雨具/通勤建议；桌面卡片需覆盖compact/medium/expanded三档信息密度；动态值全部绑定dataModel path；仅声明refresh_weather、switch_location、set_weather_alert、open_weather_detail等action。"),
    new BenchCase("market_quote_watch", "行情报价卡片", "股票/基金/ETF/加密货币", "none", "使用示例行情数据为\"沪深300ETF 510300\"和\"比特币 BTC\"生成A2UI行情UI：展示标的名称/代码、价格、涨跌额/幅、市场状态、趋势点、关键指标、相关新闻和风险提示；桌面卡片给compact/medium/expanded三档；所有动态值通过dataModel绑定；加入数据延迟和非投资建议提示；只声明refresh_quote、open_chart、add_watchlist、set_price_alert、compare_symbol等action。"),
    new BenchCase("calendar_meeting_plan", "日程会议时间线", "日程/会议", "calendar_query", "查询 2026-06-24 的日程，生成A2UI日程UI：展示今天日期、会议数量、空闲时间、时间线、冲突提示、下一场会议和准备清单；桌面卡片按compact/medium/expanded展示；会议按钮仅声明join_meeting、open_calendar、reschedule_event、create_prep_note、mark_prep_done等事件，不要自动改期。"),
    new BenchCase("commute_route_compare", "通勤路线对比", "通勤/路线", "none", "使用示例路况数据生成A2UI通勤UI：从\"上海虹桥站\"到\"陆家嘴中心\"，对比2-3条路线，展示ETA、到达时间、费用、步行/换乘、拥堵或延误原因、推荐路线步骤；桌面卡片突出目的地、ETA和异常；action仅声明start_navigation、switch_route、share_eta、set_commute_alert、open_map。"),
    new BenchCase("trip_status_timeline", "航班火车行程状态", "航班/火车", "none", "使用示例行程数据生成A2UI行程状态UI：展示航班 MU5101 或高铁 G16 的行程号、准点/延误状态、出发/到达、航站楼或站台、座位、时间线、异常说明和更新时间；桌面卡片支持compact/medium/expanded；只声明refresh_trip、open_ticket、check_in、navigate_to_terminal、set_delay_alert等action。"),
    new BenchCase("order_delivery_tracking", "外卖物流追踪", "外卖/物流", "food_search", "使用示例订单数据生成A2UI订单追踪UI：展示外卖或快递订单状态、预计送达ETA、进度时间线、配送员/承运商、包裹详情、异常和处理按钮；桌面卡片突出状态和ETA；只声明refresh_order、contact_courier、change_address、open_order、report_issue等action；改地址或取消等高影响操作必须提示二次确认。"),
    new BenchCase("sports_live_score", "体育赛事比分", "体育赛事", "none", "使用示例比赛数据生成A2UI体育UI：展示湖人 vs 勇士的比分、比赛状态、关键事件时间线、技术统计和下一场比赛；桌面卡片三档信息密度，compact显示队名+比分+状态，medium加入关键事件，expanded加入统计和赛程/积分榜入口；仅声明refresh_score、follow_team、set_game_alert、open_standings、watch_highlights等action。"),
    new BenchCase("news_hot_topic_brief", "新闻热点摘要", "新闻/热点", "web_search", "搜索\"生成式 UI 在移动应用中的落地方式\"，生成A2UI新闻摘要UI：展示主题、更新时间、来源数量、3-5条新闻卡、事件时间线、观点/影响区和后续追问入口；没有实时数据时不要声称最新；action只声明open_source、follow_topic、reduce_similar_news、ask_followup、refresh_news。"),
    new BenchCase("task_todo_breakdown", "任务待办拆解", "任务/待办", "none", "基于任务上下文\"下周完成GenUI评测报告、补充测试用例、汇总性能指标并准备评审\"，生成A2UI任务UI：按今天/本周/以后分组，展示优先级、截止时间、状态、负责人和推荐下一步；桌面卡片显示最关键待办；只声明mark_done、snooze_task、edit_task、create_reminder、assign_task等action，不要自动创建提醒或分配任务。"),
    new BenchCase("inbox_im_summary", "邮件IM摘要", "邮件/IM摘要", "none", "使用示例收件箱数据生成A2UI收件箱摘要UI：展示未读/重要/待回复数量、重要线程卡片、紧急度、摘要、建议动作和快速回复草稿；桌面卡片显示最紧急线程或Top 3线程；只声明quick_reply、mark_read、archive_thread、create_task、open_thread等action，发送消息前必须由宿主二次确认。"),
    new BenchCase("personal_budget_overview", "个人财务预算", "个人财务/预算", "none", "使用示例账单数据生成A2UI个人财务UI：展示本月支出、预算剩余、分类支出、即将到期账单、异常消费提醒和节省建议；桌面卡片突出预算剩余；加入财务信息提示；只声明add_expense、set_budget、open_bill、export_report、create_saving_goal等action，不要提供个性化金融建议或保证收益。"),
    new BenchCase("commerce_product_compare", "电商商品比价", "电商/比价", "none", "使用示例商品数据生成A2UI商品对比UI：比较3-5款降噪耳机，展示商品卡、价格、评分、库存、配送、核心规格、对比表和推荐理由；桌面卡片突出最低价/优惠；没有实时数据时不要声称价格实时；只声明open_product、compare_product、add_to_cart、set_price_drop_alert、save_product等action。"),
    new BenchCase("health_activity_progress", "健康运动进度", "健康/运动", "none", "使用示例健康数据生成A2UI健康运动UI：展示今日步数、睡眠、心率、目标完成率、趋势、温和建议和饮水/运动提醒入口；桌面卡片三档密度；避免诊断/治疗表达，加入专业护理提示；只声明log_activity、set_goal、open_trend、remind_hydration、start_workout等action。"),
    new BenchCase("smart_home_control", "智能家居控制", "智能家居", "none", "使用示例设备数据生成A2UI智能家居UI：展示家庭状态、房间/设备列表、当前值、开关状态、异常提醒、常用场景按钮和能耗摘要；桌面卡片优先展示常用控制；只声明toggle_device、set_temperature、run_scene、open_device_detail、view_camera等action，解锁/关闭安防等敏感动作必须声明需要确认。"),
    new BenchCase("local_restaurant_recommend", "本地餐厅推荐", "本地生活/餐厅", "food_search", "帮我找上海陆家嘴附近适合商务午餐的餐厅，生成A2UI本地生活UI：展示地点/餐厅列表、评分、距离、人均、营业状态、特色、推荐理由和筛选项；桌面卡片三档密度；没有实时数据时不要声称营业状态准确；只声明reserve_place、navigate_to_place、call_place、save_place、filter_results等action。"),
    new BenchCase("learning_course_plan", "学习课程计划", "学习/课程", "none", "基于\"本周学习A2UI协议和ArkTS组件开发\"的目标，生成A2UI学习UI：展示课程进度、今日计划、复习项、测验入口、建议节奏和连续学习状态；桌面卡片突出今日目标；只声明start_lesson、mark_complete、generate_quiz、review_flashcards、adjust_plan等action，不要假定用户真实进度。"),
    new BenchCase("devops_service_monitor", "DevOps服务监控", "DevOps/服务监控", "none", "使用示例监控数据生成A2UI DevOps监控UI：展示支付服务健康状态、错误率、P95延迟、告警列表、部署记录和Runbook建议排查步骤；桌面卡片突出健康状态与告警数；只声明open_logs、acknowledge_alert、silence_alert、open_runbook、rollback_deploy等action，回滚和静默告警必须确认。"),
    new BenchCase("enterprise_approval_crm", "企业审批CRM", "企业审批/CRM", "none", "使用示例企业流程数据生成A2UI企业流程UI：展示待审批/客户事项、负责人、截止时间、优先级、风险和建议下一步；桌面卡片突出紧急数量、Top pending items和完整操作列表；只声明approve_item、reject_item、request_changes、assign_owner、open_record等action，批准/拒绝等不可逆动作必须确认并保留审计。"),
]
