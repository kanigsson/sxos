with Ada.Real_Time; use Ada.Real_Time;
with ESP32S3.GPIO;
with ESP32S3.I2C; use ESP32S3.I2C;
with ESP32S3.Log; use ESP32S3.Log;

package body Gauge_IO with SPARK_Mode => Off is
   Addr : constant Slave_Address := 16#63#;
   Charge_Pin : constant ESP32S3.GPIO.Pin_Id := 21;
   procedure Configure is
   begin
      ESP32S3.GPIO.Configure (Charge_Pin, ESP32S3.GPIO.Input);
   end Configure;
   procedure Charging (Value : out Boolean) is
   begin
      Value := ESP32S3.GPIO.Read (Charge_Pin);
   end Charging;
   procedure Read_Reg (Reg : Bytes.Byte; Value : out Bytes.Byte; OK : out Boolean) is
      Bus : Session;
      Rx : Byte_Array (0 .. 0) := (others => 0);
   begin
      Acquire (Bus, I2C0);
      Write_Read (Bus, Addr, (0 => Byte (Reg)), Rx, OK);
      Release (Bus);
      Value := (if OK then Bytes.Byte (Rx (0)) else 0);
   end Read_Reg;
   procedure Write_Reg (Reg, Value : Bytes.Byte; OK : out Boolean) is
      Bus : Session;
   begin
      Acquire (Bus, I2C0);
      Write (Bus, Addr, (Byte (Reg), Byte (Value)), OK);
      Release (Bus);
   end Write_Reg;
   procedure Pause (Ms : Positive) is
   begin
      delay until Clock + Milliseconds (Ms);
   end Pause;
   procedure Log_Upload is
   begin
      Put_Line ("[gauge] uploading the X4 Pro battery profile");
   end Log_Upload;
   procedure Log_Ready (Ready : Boolean) is
   begin
      Put_Line ("[gauge] CW2017 " & (if Ready then "ready" else "not ready"));
   end Log_Ready;
end Gauge_IO;
