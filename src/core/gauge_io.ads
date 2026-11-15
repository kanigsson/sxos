with Bytes;

--  CW2017 transport and charger GPIO. Each synchronous register call owns
--  and releases its I2C session; outputs are initialized even on failure.
package Gauge_IO
  with SPARK_Mode => On, Abstract_State => Device, Initializes => Device
is
   procedure Configure with Global => (In_Out => Device);
   procedure Charging (Value : out Boolean) with Global => (In_Out => Device);
   procedure Read_Reg (Reg : Bytes.Byte; Value : out Bytes.Byte; OK : out Boolean)
     with Global => (In_Out => Device);
   procedure Write_Reg (Reg, Value : Bytes.Byte; OK : out Boolean)
     with Global => (In_Out => Device);
   procedure Pause (Ms : Positive) with Global => (In_Out => Device);
   procedure Log_Upload with Global => (In_Out => Device);
   procedure Log_Ready (Ready : Boolean) with Global => (In_Out => Device);
end Gauge_IO;
