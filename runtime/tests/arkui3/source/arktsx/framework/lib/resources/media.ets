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

export class media {

    static clearNight: string = `<svg width="64" height="64" viewBox="0 0 64 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M24 9C22.7145 11.9049 22 15.119 22 18.5C22 31.4787 32.5213 42 45.5 42C48.8809 42 52.0942 41.2844 54.999 39.999C51.3501 48.2454 43.0978 54 33.5 54C20.5213 54 10 43.4787 10 30.5C10 20.9023 15.7538 12.649 24 9Z" fill="#F7CE00"/>
</svg>`

    static cloudy: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M28 24C36.3686 24 43.5355 29.1404 46.5186 36.4355C47.6316 36.1507 48.7982 36 50 36C57.732 36 64 42.268 64 50C64 57.732 57.732 64 50 64H28C16.9543 64 8 55.0457 8 44C8 32.9543 16.9543 24 28 24Z" fill="white"/>
</svg>`

    static foggy: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<rect x="21" y="46" width="6" height="18" rx="3" transform="rotate(90 21 46)" fill="white"/>
<rect x="45" y="46" width="6" height="18" rx="3" transform="rotate(90 45 46)" fill="white"/>
<rect x="69" y="46" width="6" height="18" rx="3" transform="rotate(90 69 46)" fill="white"/>
<rect x="21" y="33" width="5" height="16" rx="2.5" transform="rotate(90 21 33)" fill="white"/>
<rect x="44" y="33" width="5" height="16" rx="2.5" transform="rotate(90 44 33)" fill="white"/>
<rect x="67" y="33" width="5" height="16" rx="2.5" transform="rotate(90 67 33)" fill="white"/>
<rect x="21" y="21" width="4" height="14" rx="2" transform="rotate(90 21 21)" fill="white"/>
<rect x="43" y="21" width="4" height="14" rx="2" transform="rotate(90 43 21)" fill="white"/>
<rect x="65" y="21" width="4" height="14" rx="2" transform="rotate(90 65 21)" fill="white"/>
<rect x="21" y="10" width="3" height="12" rx="1.5" transform="rotate(90 21 10)" fill="white"/>
<rect x="42" y="10" width="3" height="12" rx="1.5" transform="rotate(90 42 10)" fill="white"/>
<rect x="63" y="10" width="3" height="12" rx="1.5" transform="rotate(90 63 10)" fill="white"/>
</svg>`

    static partlyCloudyDay: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<circle cx="38" cy="34" r="19" fill="#F7CE00"/>
<path d="M20 24C28.3686 24 35.5355 29.1404 38.5186 36.4355C39.6316 36.1507 40.7982 36 42 36C49.732 36 56 42.268 56 50C56 57.732 49.732 64 42 64H20C8.9543 64 0 55.0457 0 44C0 32.9543 8.9543 24 20 24Z" fill="white"/>
<rect x="36" width="4" height="10" rx="2" fill="#F7CE00"/>
<rect x="62" y="36" width="4" height="10" rx="2" transform="rotate(-90 62 36)" fill="#F7CE00"/>
<rect x="56.3828" y="18.4434" width="4" height="10" rx="2" transform="rotate(-135 56.3828 18.4434)" fill="#F7CE00"/>
<rect x="12.543" y="11.3726" width="4" height="10" rx="2" transform="rotate(-45 12.543 11.3726)" fill="#F7CE00"/>
</svg>`

    static partlyCloudyNight: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M42.916 6.22656C41.6866 8.89642 41 11.8679 41 15C41 26.598 50.402 36 62 36C64.4857 36 66.87 35.5663 69.083 34.7734C65.7598 41.9898 58.4658 47 50 47C38.402 47 29 37.598 29 26C29 16.8881 34.8039 9.13315 42.916 6.22656Z" fill="#F7CE00"/>
<circle cx="24" cy="44" r="20" fill="white"/>
<circle cx="46" cy="50" r="14" fill="white"/>
<rect x="24" y="56" width="22" height="8" fill="white"/>
</svg>`

    static rainy: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M28 8C36.3686 8 43.5355 13.1404 46.5186 20.4355C47.6316 20.1507 48.7982 20 50 20C57.732 20 64 26.268 64 34C64 41.732 57.732 48 50 48H28C16.9543 48 8 39.0457 8 28C8 16.9543 16.9543 8 28 8Z" fill="white"/>
<rect x="22.0703" y="51.0828" width="4" height="8" rx="2" transform="rotate(15 22.0703 51.0828)" fill="white"/>
<rect x="33.0703" y="51.0828" width="4" height="8" rx="2" transform="rotate(15 33.0703 51.0828)" fill="white"/>
<rect x="44.0703" y="51.0828" width="4" height="8" rx="2" transform="rotate(15 44.0703 51.0828)" fill="white"/>
</svg>`

    static snowy: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M28 6C36.3686 6 43.5355 11.1404 46.5186 18.4355C47.6316 18.1507 48.7982 18 50 18C57.732 18 64 24.268 64 32C64 39.732 57.732 46 50 46H28C16.9543 46 8 37.0457 8 26C8 14.9543 16.9543 6 28 6Z" fill="white"/>
<rect x="26" y="48" width="2" height="12" rx="1" fill="white"/>
<rect x="30.4844" y="49.0503" width="2" height="12" rx="1" transform="rotate(45 30.4844 49.0503)" fill="white"/>
<rect x="31.8984" y="57.5356" width="2" height="12" rx="1" transform="rotate(135 31.8984 57.5356)" fill="white"/>
<rect x="33" y="53" width="2" height="12" rx="1" transform="rotate(90 33 53)" fill="white"/>
<rect x="44" y="49" width="2" height="10" rx="1" fill="white"/>
<path d="M47.3787 50.2929C47.7692 49.9024 48.4024 49.9024 48.7929 50.2929C49.1834 50.6834 49.1834 51.3166 48.7929 51.7071L43.136 57.364C42.7455 57.7545 42.1123 57.7545 41.7218 57.364C41.3313 56.9734 41.3313 56.3403 41.7218 55.9497L47.3787 50.2929Z" fill="white"/>
<path d="M48.5507 56.1388C48.9412 56.5294 48.9412 57.1625 48.5507 57.5531C48.1602 57.9436 47.527 57.9436 47.1365 57.5531L41.4796 51.8962C41.0891 51.5057 41.0891 50.8725 41.4796 50.482C41.8702 50.0915 42.5033 50.0915 42.8939 50.482L48.5507 56.1388Z" fill="white"/>
<rect x="50" y="53" width="2" height="10" rx="1" transform="rotate(90 50 53)" fill="white"/>
</svg>`

    static stormy: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M28 2C36.3686 2 43.5355 7.1404 46.5186 14.4355C47.6316 14.1507 48.7982 14 50 14C57.732 14 64 20.268 64 28C64 35.732 57.732 42 50 42H28C16.9543 42 8 33.0457 8 22C8 10.9543 16.9543 2 28 2Z" fill="white"/>
<path d="M42 30L36 44H48L25 62L32 48H20L42 30Z" fill="#F7CE00"/>
</svg>`

    static sunny: string = `<svg width="64" height="64" viewBox="0 0 64 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<circle cx="32" cy="32" r="18" fill="#F7CE00"/>
<rect x="30" width="4" height="10" rx="2" fill="#F7CE00"/>
<rect y="34" width="4" height="10" rx="2" transform="rotate(-90 0 34)" fill="#F7CE00"/>
<rect x="54" y="34" width="4" height="10" rx="2" transform="rotate(-90 54 34)" fill="#F7CE00"/>
<rect x="10.7852" y="56.0417" width="4" height="10" rx="2" transform="rotate(-135 10.7852 56.0417)" fill="#F7CE00"/>
<rect x="48.9688" y="17.8579" width="4" height="10" rx="2" transform="rotate(-135 48.9688 17.8579)" fill="#F7CE00"/>
<rect x="7.95703" y="10.7869" width="4" height="10" rx="2" transform="rotate(-45 7.95703 10.7869)" fill="#F7CE00"/>
<rect x="46.1406" y="48.9705" width="4" height="10" rx="2" transform="rotate(-45 46.1406 48.9705)" fill="#F7CE00"/>
<rect x="30" y="54" width="4" height="10" rx="2" fill="#F7CE00"/>
</svg>
`

    static sunrise: string = `<svg width="64" height="64" viewBox="0 0 64 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M40.4564 57.572C41.877 58.4243 43.72 57.964 44.5726 56.5436C45.4249 55.123 44.9647 53.28 43.5443 52.4274L33.5443 46.4274C32.5942 45.8574 31.4064 45.8574 30.4564 46.4274L20.4564 52.4274C19.036 53.28 18.5757 55.123 19.428 56.5436C20.2806 57.964 22.1237 58.4243 23.5443 57.572L32.0003 52.4987L40.4564 57.572Z" fill="white"/>
<path d="M50 36C50 36 41.9411 36 32 36C22.0589 36 14 36 14 36C14 26.0589 22.0589 18 32 18C41.9411 18 50 26.0589 50 36Z" fill="#F7CE00"/>
<rect x="30" y="4" width="4" height="10" rx="2" fill="#F7CE00"/>
<rect y="36" width="4" height="10" rx="2" transform="rotate(-90 0 36)" fill="#F7CE00"/>
<rect x="54" y="36" width="4" height="10" rx="2" transform="rotate(-90 54 36)" fill="#F7CE00"/>
<rect x="48.9688" y="21.8579" width="4" height="10" rx="2" transform="rotate(-135 48.9688 21.8579)" fill="#F7CE00"/>
<rect x="7.95703" y="14.7869" width="4" height="10" rx="2" transform="rotate(-45 7.95703 14.7869)" fill="#F7CE00"/>
</svg>`

    static sunset: string = `<svg width="64" height="64" viewBox="0 0 64 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="M40.4564 46.428C41.877 45.5757 43.72 46.036 44.5726 47.4564C45.4249 48.877 44.9647 50.72 43.5443 51.5726L33.5443 57.5726C32.5942 58.1426 31.4064 58.1426 30.4564 57.5726L20.4564 51.5726C19.036 50.72 18.5757 48.877 19.428 47.4564C20.2806 46.036 22.1237 45.5757 23.5443 46.428L32.0003 51.5013L40.4564 46.428Z" fill="white"/>
<path d="M50 36C50 36 41.9411 36 32 36C22.0589 36 14 36 14 36C14 26.0589 22.0589 18 32 18C41.9411 18 50 26.0589 50 36Z" fill="#F7CE00"/>
<rect x="30" y="4" width="4" height="10" rx="2" fill="#F7CE00"/>
<rect y="36" width="4" height="10" rx="2" transform="rotate(-90 0 36)" fill="#F7CE00"/>
<rect x="54" y="36" width="4" height="10" rx="2" transform="rotate(-90 54 36)" fill="#F7CE00"/>
<rect x="48.9688" y="21.8579" width="4" height="10" rx="2" transform="rotate(-135 48.9688 21.8579)" fill="#F7CE00"/>
<rect x="7.95703" y="14.7869" width="4" height="10" rx="2" transform="rotate(-45 7.95703 14.7869)" fill="#F7CE00"/>
</svg>`

    static windy: string = `<svg width="72" height="64" viewBox="0 0 72 64" fill="none" xmlns="http://www.w3.org/2000/svg">
<rect x="56" y="29" width="6" height="50" rx="3" transform="rotate(90 56 29)" fill="white"/>
<rect x="48" y="39" width="6" height="42" rx="3" transform="rotate(90 48 39)" fill="white"/>
<rect x="31" y="19" width="6" height="25" rx="3" transform="rotate(90 31 19)" fill="white"/>
<path d="M28 22C31.866 22 35 18.866 35 15C35 11.134 31.866 8 28 8C24.134 8 21 11.134 21 15" stroke="white" stroke-width="6" stroke-linecap="round"/>
<path d="M53 32C58.5228 32 63 27.5228 63 22C63 16.4772 58.5228 12 53 12C47.4772 12 43 16.4772 43 22" stroke="white" stroke-width="6" stroke-linecap="round"/>
<path d="M45 42C48.866 42 52 45.134 52 49C52 52.866 48.866 56 45 56C41.134 56 38 52.866 38 49" stroke="white" stroke-width="6" stroke-linecap="round"/>
</svg>`

}
