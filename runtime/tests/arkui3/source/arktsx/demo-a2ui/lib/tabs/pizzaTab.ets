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
    A2UIImage as Image,
    ImageVariant,
    List,
    ListDirection,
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

@memo
export function Gap(): void {
    Container({
        height: 12,
        color: Color.Transparent,
    }) { }
}

@memo
export function TabPizza(): void {
    MockSurface() {
        Container({
            width: 500,
            maxHeight: 600
        }) {
            List({
                direction: ListDirection.Vertical
            }) {
                PizzaCard(
                    "Pizza",
                    "Address"
                )
                Gap()
                PizzaCard(
                    "Pizza Pizza Super Mega Duper VIP Pizza PiZzA SALE VIP pizza (&&&)",
                    "Address"
                )
                Gap()
                PizzaCard(
                    "Pizza",
                    "Address Address Address Address Address Address Address AddressAddress Address Address AddressAddressAddressAddress"
                )
                Gap()
                PizzaCard(
                    "Pizza Pizza Super Mega Duper VIP Pizza PiZzA SALE VIP pizza (&&&)",
                    "Address Address Address Address Address Address Address AddressAddress Address Address AddressAddressAddressAddress"
                )
                Gap()
                PizzaCard(
                    "Pizza",
                    "Address"
                )
                Gap()
            }
        }
    }
}

/**
 * Generate star rating string
 */
@memo
function generateStars(rating: int): string {
    return '★'.repeat(rating) + '☆'.repeat(5 - rating);
}

@memo
function PizzaCard(
    placeName: string,
    placeAddress: string
) {
    Button({
        variant: ButtonVariant.Borderless,
        action: {
            invoke: (invoker: DynamicValueResolver) => {
                console.log('[PLACE CARD] clicked. You want to see more info about this place?')
            }
        } as Action
    }) {
        Card({}) {
            Row({
                justify: A2UIJustify.Start,
                align: A2UIAlign.Start
            }) {
                Image({
                    variant: ImageVariant.SmallFeature
                })

                Column({
                    justify: A2UIJustify.Stretch,
                    align: A2UIAlign.Start
                }) {
                    Row({
                        justify: A2UIJustify.End,
                        align: A2UIAlign.Center
                    }) {
                        Row({
                            justify: A2UIJustify.Start,
                            align: A2UIAlign.Center
                        }) {
                            // name
                            Text({
                                text: placeName,
                                variant: TextVariant.H2
                            })
                        }
                        // distance
                        Text({
                            text: "200 m",
                            variant: TextVariant.H4
                        })
                    }
                    Text({
                        text: `${generateStars(3)}`,
                        variant: TextVariant.H1
                    })
                    // address
                    Text({
                        text: placeAddress,
                        variant: TextVariant.H4
                    })
                }
            }
        }
    }
}
