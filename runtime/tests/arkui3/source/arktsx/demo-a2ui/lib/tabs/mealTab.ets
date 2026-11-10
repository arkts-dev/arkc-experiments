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
    List,
    ListDirection,
    Icon,
    A2UIImage as Image,
    ImageVariant,
    Action,
    MockSurface,
    DynamicValueResolver,
} from "arktsx.a2ui"
import {
    Container,
    SizePolicy,
} from "arktsx.ui"

@memo
export function TabMeal(): void {
    MockSurface() {
        Container({
            width: 500,
            maxHeight: 600
        }) {
            Column({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Center
            }) {
                // CategoriesCard()
                List({
                    direction: ListDirection.Vertical
                }) {
                    ReceiptComponent()
                }
            }
        }
    }
}

@memo
function CategoryButton(
    iconName: string,
    categoryName: string
) {
    Column({
        justify: A2UIJustify.Stretch,
        align: A2UIAlign.Center
    }) {
        Button({
            variant: ButtonVariant.Default,
            action: {
                invoke: (invoker: DynamicValueResolver) => {
                    console.log(`[CategoryButton] "${categoryName}" category clicked!`)
                }
            } as Action
        }) {
            Image({ variant: ImageVariant.Avatar, url: iconName })
        }
        Text({ text: categoryName, variant: TextVariant.H4 })
    }
}

@memo
function CategoriesCard() {
    List({
        direction: ListDirection.Horizontal
    }) {
        CategoryButton("resources/icons8-breakfast-94.png", "breakfast")
        CategoryButton("resources/icons8-salad-94.png", "salad")
        CategoryButton("resources/icons8-soup-94.png", "soup")
        CategoryButton("resources/icons8-pizza-94.png", "pizza")
        CategoryButton("resources/icons8-sushi-94.png", "sushi")
        CategoryButton("resources/icons8-hamburger-94.png", "burger")
        CategoryButton("resources/icons8-dessert-94.png", "dessert")
        CategoryButton("resources/icons8-drink-94.png", "drink")
    }
}

@memo
function DishCard() {
    Card({}) {
        Row({
            justify: A2UIJustify.Stretch,
            align: A2UIAlign.Center
        }) {
            Image({ variant: ImageVariant.SmallFeature })
            Column({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Stretch,
            }) {
                Text({
                    text: "Colorado",
                    variant: TextVariant.H2
                })
                Text({
                    text: "Y 98",
                    variant: TextVariant.H3
                })
            }
            Row({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Center
            }) {
                Button({
                    variant: ButtonVariant.Default,
                    action: {
                        invoke: (invoker: DynamicValueResolver) => {
                            console.log(`[Increment] increment dish count clicked!`)
                        }
                    } as Action
                }) {
                    Text({
                        text: "+",
                    })
                }
                Text({
                    text: "128",
                    variant: TextVariant.H4
                })
                Button({
                    variant: ButtonVariant.Default,
                    action: {
                        invoke: (invoker: DynamicValueResolver) => {
                            console.log(`[Decrement] decrement dish count clicked!`)
                        }
                    } as Action
                }) {
                    Text({
                        text: "-",
                    })
                }
            }
        }
    }
}

@memo
function ReceiptComponent() {
    Column({
        justify: A2UIJustify.Start,
        align: A2UIAlign.Center
    }) {
        OrderInfoCard()
        DishesCard()
        TotalPriceCard()
    }
}

@memo
function OrderInfoCard() {
    Card({}) {
        Column({
            justify: A2UIJustify.Stretch,
            align: A2UIAlign.Start
        }) {
            Text({ text: "Order info" })
            Divider({})
            Row({
                justify: A2UIJustify.Start,
                align: A2UIAlign.Center
            }) {
                Column({
                    justify: A2UIJustify.Stretch,
                    align: A2UIAlign.Start
                }) {
                    Text({ text: "Order number" })
                    Text({ text: "Order status" })
                    Text({ text: "Order time" })
                    Text({ text: "Organization name" })
                }
                Column({
                    justify: A2UIJustify.Stretch,
                    align: A2UIAlign.Start
                }) {
                    Text({ text: "1234567890" })
                    Text({ text: "In process" })
                    Text({ text: "10:00" })
                    Text({ text: "Starbucks" })
                }
            }
        }
    }
}

@memo
function DishesCard() {
    Card({}) {
        Column({
            justify: A2UIJustify.Stretch,
            align: A2UIAlign.Start
        }) {
            Text({ text: "Dishes:" })
            Divider({})
            Column({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Start
            }) {
                Row({
                    justify: A2UIJustify.Start,
                    align: A2UIAlign.Center
                }) {
                    Image({ variant: ImageVariant.Avatar })
                    Column({}) {
                        Text({ text: "Burger" })
                        Text({ text: "Additional info..." })
                        Row({
                            justify: A2UIJustify.SpaceBetween,
                            align: A2UIAlign.Center
                        }) {
                            Text({ text: "1 piece" })
                            Text({ text: "43 $" })
                        }
                    }
                }
                Row({
                    justify: A2UIJustify.Start,
                    align: A2UIAlign.Center
                }) {
                    Image({ variant: ImageVariant.Avatar })
                    Column({}) {
                        Text({ text: "Burger" })
                        Text({ text: "Additional info..." })
                        Row({
                            justify: A2UIJustify.SpaceBetween,
                            align: A2UIAlign.Center
                        }) {
                            Text({ text: "1 piece" })
                            Text({ text: "43 $" })
                        }
                    }
                }
                Row({
                    justify: A2UIJustify.Start,
                    align: A2UIAlign.Center
                }) {
                    Image({ variant: ImageVariant.Avatar })
                    Column({}) {
                        Text({ text: "Burger" })
                        Text({ text: "Additional info..." })
                        Row({
                            justify: A2UIJustify.SpaceBetween,
                            align: A2UIAlign.Center
                        }) {
                            Text({ text: "1 piece" })
                            Text({ text: "43 $" })
                        }
                    }
                }
            }
        }
    }
}

@memo
function TotalPriceCard() {
    Card({}) {
        Column({
            justify: A2UIJustify.Stretch,
            align: A2UIAlign.Start
        }) {
            Text({ text: "Prices:" })
            Divider({})
            Column({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Center
            }) {
                Row({
                    justify: A2UIJustify.SpaceBetween,
                    align: A2UIAlign.Center
                }) {
                    Text({ text: "Summary" })
                    Text({ text: "43$" })
                }
                Row({
                    justify: A2UIJustify.SpaceBetween,
                    align: A2UIAlign.Center
                }) {
                    Text({ text: "Delivery" })
                    Text({ text: "6$" })
                }
                Row({
                    justify: A2UIJustify.SpaceBetween,
                    align: A2UIAlign.Center
                }) {
                    Text({ text: "Percent" })
                    Text({ text: "3$" })
                }
            }
            Divider({})
            Row({
                justify: A2UIJustify.End,
                align: A2UIAlign.Center
            }) {
                Text({ text: "Summary 50.90$" })
            }
            Row({
                justify: A2UIJustify.SpaceBetween,
                align: A2UIAlign.Center
            }) {
                Button({
                    variant: ButtonVariant.Default,
                    action: {
                        invoke: (invoker: DynamicValueResolver) => {
                            console.log(`[Receipt] Cancel clicked!`)
                        }
                    } as Action
                }) {
                    Text({ text: "Cancel" })
                }
                Button({
                    variant: ButtonVariant.Primary,
                    action: {
                        invoke: (invoker: DynamicValueResolver) => {
                            console.log(`[Receipt] Order clicked!`)
                        }
                    } as Action
                }) {
                    Text({ text: "Order" })
                }
            }
        }
    }
}
