with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Type_Views with
  Pure,
  Always_Terminates
is

   function Resolve (All_Types : Type_Array; Row : Big) return Big with
     Pre  => All_Types'First = 0 and then Row in 0 .. All_Types'Length - 1,
     Post => Resolve'Result in 0 .. All_Types'Length - 1;

   function Member_Bound (All_Types : Type_Array; Words : Word_Array) return Length with
     Pre => All_Types'First = 0;

   procedure Build
     (All_Types   : Type_Array;
      Words       : Word_Array;
      Pools       : Pool_Array;
      Views       : in out Type_View_Row_Array;
      Members     : in out Type_Member_Row_Array;
      Member_Made : out Length;
      Ok          : out Boolean)
   with
     Pre  => All_Types'First = 0 and then Words'First = 0 and then Views'First = 0 and then Members'First = 0
       and then Views'Length = All_Types'Length,
     Post => Member_Made <= Members'Length;

end Lw.Type_Views;
