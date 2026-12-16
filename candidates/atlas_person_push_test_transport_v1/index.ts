// Exact held Edge entrypoint. Deployment requires separate approval.
import webpush from "npm:web-push@3.6.7";
import { makeHandler } from "./dispatcher.ts";
Deno.serve(makeHandler({send:webpush.sendNotification.bind(webpush),fetch:globalThis.fetch.bind(globalThis),env:(key)=>Deno.env.get(key)}));
