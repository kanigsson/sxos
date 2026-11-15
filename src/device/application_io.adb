with ESP32S3.GPIO;
with ESP32S3.Log;
with Interfaces.C;

package body Application_IO with SPARK_Mode => Off is
   function Pin (Which : Button) return ESP32S3.GPIO.Pin_Id is
     (if Which = Left then 0 else 7);
   function Bare_Heap_Free return Interfaces.C.size_t
     with Import, Convention => C, External_Name => "__bare_heap_free_bytes";
   procedure Configure_Buttons is
   begin
      for B in Button loop
         ESP32S3.GPIO.Configure (Pin (B), ESP32S3.GPIO.Input, ESP32S3.GPIO.Pull_Up);
      end loop;
   end Configure_Buttons;
   function Down (Which : Button) return Boolean is
   begin
      return not ESP32S3.GPIO.Read (Pin (Which));
   end Down;
   function Heap_Free return Natural is
      use type Interfaces.C.size_t;
      Free : constant Interfaces.C.size_t := Bare_Heap_Free;
   begin
      return Natural (Interfaces.C.size_t'Min (Free, Interfaces.C.size_t (Natural'Last)));
   end Heap_Free;
   procedure Put (Value : String) is
   begin
      ESP32S3.Log.Put (Value);
   end Put;
   procedure Put (Value : Integer) is
   begin
      ESP32S3.Log.Put (Value);
   end Put;
   procedure Put_Line (Value : String) is
   begin
      ESP32S3.Log.Put_Line (Value);
   end Put_Line;
end Application_IO;
