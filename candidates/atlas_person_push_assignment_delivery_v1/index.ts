// Held exact assignment Edge carrier; no deployment or activation here.
import webpush from "npm:web-push@3.6.7";
import {makeHandler} from "./dispatcher.ts";
Deno.serve(makeHandler({send:webpush.sendNotification.bind(webpush),fetch:globalThis.fetch.bind(globalThis),env:key=>Deno.env.get(key)}));
