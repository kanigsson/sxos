with Reading_Settings;
with Store_Record;

--  A client proof over arbitrary preferences and the actual flash record.
procedure Check_Stored_Settings (Prefs : Reading_Settings.Values)
  with SPARK_Mode, Ghost
is
   use type Reading_Settings.Values;
   use type Store_Record.Key;
   Image : Store_Record.Image;
   K     : Store_Record.Key;
   P     : Store_Record.Payload;
   Valid : Boolean;
begin
   Store_Record.Encode
     (Store_Record.Settings_Key, Reading_Settings.To_Payload (Prefs), Image);
   Store_Record.Decode (Image, K, P, Valid);
   pragma Assert (Valid and then K = Store_Record.Settings_Key
                  and then Reading_Settings.From_Payload (P) = Prefs);
end Check_Stored_Settings;
