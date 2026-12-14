/**
 * One trigger per object, no logic here: everything is delegated to the handler.
 */
trigger AccountTrigger on Account (before insert, before update, after update) {
    AccountTriggerHandler.run();
}
