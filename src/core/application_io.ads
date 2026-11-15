--  Navigation GPIO and diagnostic output for the application loop.
package Application_IO
  with SPARK_Mode => On, Abstract_State => Device, Initializes => Device
is
   type Button is (Left, Right);
   procedure Configure_Buttons with Global => (In_Out => Device);
   function Down (Which : Button) return Boolean
     with Side_Effects, Global => (In_Out => Device);
   function Heap_Free return Natural
     with Side_Effects, Global => (In_Out => Device);
   procedure Put (Value : String) with Global => (In_Out => Device);
   procedure Put (Value : Integer) with Global => (In_Out => Device);
   procedure Put_Line (Value : String) with Global => (In_Out => Device);
end Application_IO;
