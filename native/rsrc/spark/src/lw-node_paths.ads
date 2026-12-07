with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Types;      use Lw.Types;
with Lw.Path_Parts;

package Lw.Node_Paths with
  Pure,
  Always_Terminates
is

   function Library_Path (Records : Record_Array; Pool : Byte_Array; Rec_Row : U32) return Span with
     Pre  => Records'First = 0 and then Pool'First = 0,
     Post => Fits (Pool'Length, Big (Library_Path'Result.First), Big (Library_Path'Result.Len));

   function Is_Foreign_Call (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Objects'First = 0 and then R in 0 .. Objects'Length - 1;

   function Component_Count (Pool : Byte_Array; S : Span) return Length with
     Pre => Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len));

   function Count_Parts (Records : Record_Array; Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array)
      return Length
   with
     Pre => Records'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0
       and then Facts'Length = Objects'Length;

   procedure Append_Parts
     (Records : Record_Array;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      Texts   : in out Text_Array;
      P       : in out Lw.Path_Parts.Part_State;
      Paths   : out Lw.Path_Parts.Node_Path_Array)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Texts'First = 0 and then P.Made <= Texts'Length and then Paths'First = 0
       and then Paths'Length = Objects'Length,
     Post => P.Made <= Texts'Length;

end Lw.Node_Paths;
