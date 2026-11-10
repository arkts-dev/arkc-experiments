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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Text,
    Row,
    Button,
    Column,
    Card,
    Divider,
    TextVariant,
    A2UIJustify,
    A2UIAlign,
    ButtonVariant,
    Action,
    MockSurface,
    DynamicValueResolver,
} from "arktsx.a2ui"
import {
    AmbientTheme,
    Container,
    SizePolicy,
    Color,
    RoundedCorners,
    indents,
    Alignment,
} from "arktsx.ui"

interface Flight {
    airline: string;
    airlineIata: string;
    flightNumber: string;
    from: string;
    fromCode: string;
    fromCountry: string;
    to: string;
    toCode: string;
    toCountry: string;
    departureTime: string;
    arrivalTime: string;
    duration: number;
    stops: number;
    connection: boolean;
    layover?: number;
}

interface FlightResult {
    type: 'direct' | 'connecting';
    flights: Flight[];
    price: number;
    // summary?: {
    //     from: string;
    //     fromCode: string;
    //     fromCountry: string;
    //     to: string;
    //     toCode: string;
    //     toCountry: string;
    //     totalDuration: number;
    //     totalStops: number;
    //     connectionHub: string;
    //     connectionHubCode: string;
    // };
}

@memo
export function Gap(): void {
    Container({
        height: 12,
        color: Color.Transparent,
    }) {}
}

// @memo
// export function Left() {
//     Container({
//         heightPolicy: SizePolicy.Wrapped,
//         width: 40,
//         color: Color.Transparent,
//     }) {
//         Container({
//             height: 6,
//             width: 6,
//             color: AmbientTheme().colors.onBackground,
//             corners: RoundedCorners.Circle,
//             padding: indents(3, 0, 0, 0),
//             alignment: Alignment.StartCenter,
//         }) {
//         }
//         Container({
//             height: 1,
//             width: 40,
//             color: AmbientTheme().colors.onBackground,
//         }) {}
//     }
// }

// @memo
// export function Right() {
//     Container({
//         heightPolicy: SizePolicy.Wrapped,
//         width: 40,
//         color: Color.Transparent,
//     }) {
//         Container({
//             height: 6,
//             width: 6,
//             color: AmbientTheme().colors.onBackground,
//             corners: RoundedCorners.Circle,
//             padding: indents(0, 0, 3, 0),
//             alignment: Alignment.EndCenter,
//         }) {
//         }
//         Container({
//             height: 1,
//             width: 40,
//             color: AmbientTheme().colors.onBackground,
//         }) {}
//     }
// }

@memo
export function TabAirTickets(): void {
    MockSurface() {
        Column({
            justify: A2UIJustify.Stretch,
            align: A2UIAlign.Stretch,
        }) {
            FlightCard()
            Gap()
            FlightCard()
            Gap()
            FlightCard()
            Gap()
            FlightCard()
            Gap()
            FlightCard()
            Gap()
            ConfirmationCard()
        }
    }
}

@memo
function ConfirmationCard() {
    Container({
        width: 480,
        heightPolicy: SizePolicy.Wrapped,
        minHeight: 100
    }) {
        Card({}) {
            Column({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Start
            }) {
                Text({
                    text: "Transferring request to our partner",
                    variant: TextVariant.H2
                })
                Divider({})
                Text({
                    text: "Book flight Yakutia Airlines YK 12345 + KKK Jakutia R654321\nMoscow - Rome Y 6789",
                    variant: TextVariant.H5
                })
                Row({
                    justify: A2UIJustify.Stretch,
                }) {
                    Button({
                        variant: ButtonVariant.Default,
                        action: {
                            invoke: (invoker: DynamicValueResolver) => {
                                console.log('[FLIGHT CARD] CANCEL!')
                            }
                        } as Action
                    }) {
                        Text({
                            text: "Cancel",
                            variant: TextVariant.H4
                        })
                    }
                    Button({
                        variant: ButtonVariant.Primary,
                        action: {
                            invoke: (invoker: DynamicValueResolver) => {
                                console.log('[FLIGHT CARD] OK!')
                            }
                        } as Action
                    }) {
                        Text({
                            text: "OK",
                            variant: TextVariant.H4
                        })
                    }
                }
            }
        }
    }
}

@memo
function FlightCard() {
    Container({
        width: 480,
        heightPolicy: SizePolicy.Wrapped,
        minHeight: 100
    }) {
        Button({
            variant: ButtonVariant.Borderless,
            action: {
                invoke: (invoker: DynamicValueResolver) => {
                    console.log('[FLIGHT CARD] clicked. You want to book?')
                }
            } as Action
        }) {
            Card({}) {
                Column({}) {
                    Row({
                        justify: A2UIJustify.Stretch,
                        align: A2UIAlign.Center
                    }) {
                        Column({}) {
                            Text({
                                text: "Moscow-Copenhagen-Rome",
                                variant: TextVariant.H4
                            })
                            Text({
                                text: "mon, July 2",
                                variant: TextVariant.H5
                            })
                        }
                        Column({
                            justify: A2UIJustify.Stretch,
                            align: A2UIAlign.End
                        }) {
                            Text({
                                text: "¥15470",
                                variant: TextVariant.H1
                            })
                        }
                    }
                    Divider({})

                    Column({
                        justify: A2UIJustify.Stretch,
                        align: A2UIAlign.Center
                    }) {
                        Row({
                            justify: A2UIJustify.Stretch,
                            align: A2UIAlign.Center
                        }) {
                            Row({
                                justify: A2UIJustify.Stretch,
                                // align: A2UIAlign.Center
                            }) {
                                Text({
                                    text: "12:40",
                                    variant: TextVariant.H2
                                })
                                Text({
                                    text: "DME",
                                    variant: TextVariant.H4
                                })
                            }
                            Text({
                                text: "2h 24m",
                                variant: TextVariant.H5
                            })
                            Row({
                                justify: A2UIJustify.Stretch,
                                // align: A2UIAlign.Center
                            }) {
                                Text({
                                    text: "15:42",
                                    variant: TextVariant.H2
                                })
                                Text({
                                    text: "CPH",
                                    variant: TextVariant.H4
                                })
                            }
                        }
                        // Left()
                        // Text({
                        //     text: "2h 24m",
                        //     variant: TextVariant.H5
                        // })
                        // Right()
                        Row({
                            justify: A2UIJustify.Stretch,
                            align: A2UIAlign.Center
                        }) {
                            Row({
                                justify: A2UIJustify.Stretch,
                                // align: A2UIAlign.Center
                            }) {
                                Text({
                                    text: "20:09",
                                    variant: TextVariant.H2
                                })
                                Text({
                                    text: "CPH",
                                    variant: TextVariant.H4
                                })
                            }
                            Text({
                                text: "1h 57m",
                                variant: TextVariant.H5
                            })
                            Row({
                                justify: A2UIJustify.Stretch,
                                // align: A2UIAlign.Center
                            }) {
                                Text({
                                    text: "22:06",
                                    variant: TextVariant.H2
                                })
                                Text({
                                    text: "FCO",
                                    variant: TextVariant.H4
                                })
                            }
                        }
                    }
                }
            }
        }
    }
}
