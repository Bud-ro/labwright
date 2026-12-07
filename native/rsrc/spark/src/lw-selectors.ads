with Lw.Rows;           use Lw.Rows;
with Lw.Structure_Work; use Lw.Structure_Work;

package Lw.Selectors with
  Pure,
  Always_Terminates
is

   procedure Read_Selectors
     (Records : Record_Array;
      List    : Index;
      Sel     : in out Selector_Array;
      Count   : out Length;
      Failed  : in out Boolean)
   with
     Pre  => Records'First = 0 and then Sel'First = 0 and then List < Records'Length,
     Post => Count <= Sel'Length;

   procedure Read_Strings
     (Records : Record_Array;
      List    : Index;
      Strings : in out Pool_String_Array;
      Count   : out Length;
      Failed  : in out Boolean)
   with
     Pre  => Records'First = 0 and then Strings'First = 0 and then List < Records'Length,
     Post => Count <= Strings'Length;

end Lw.Selectors;
