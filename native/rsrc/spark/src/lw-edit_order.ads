with Lw.Rows;      use Lw.Rows;
with Lw.Rules;     use Lw.Rules;
with Lw.Store;     use Lw.Store;
with Lw.Types;     use Lw.Types;
with Lw.Maps;      use Lw.Maps;

package Lw.Edit_Order with
  Always_Terminates
is

   type Phase is (Deviations_Phase, Section_Loop, Section_End, Heaps_Phase);

   function Phase_Of (Why : Refusal) return Phase is
     (if Why.Table = Code (T_Section) then Section_Loop
      elsif (Why.Table = Code (T_Heap) or else Why.Table = Code (T_Opaque)) and then Why.Rule = U32 (Code (Section_Body))
      then Section_End
      elsif Why.Table = Code (T_Heap) or else Why.Table = Code (T_Record) or else Why.Table = Code (T_Item)
      then Heaps_Phase
      else Deviations_Phase);

   procedure Check
     (Sections    : Section_Array;
      Deviations  : Deviation_Array;
      Type_Rows   : Type_Array;
      Word_Rows   : Word_Array;
      Text_Rows   : Text_Array;
      Pools       : Pool_Array;
      Maps        : Map_Array;
      Entry_Rows  : Entry_Array;
      Heap_Types  : Heap_Types_Array;
      Pool        : Byte_Array;
      Store       : Byte_Array;
      Where       : Region_Map;
      Owned       : in out Byte_Array;
      Type_Dev    : in out U32_Array;
      Earlier     : Boolean;
      Earlier_Why : Refusal;
      Refused     : out Boolean;
      Why         : out Refusal) with
     Pre => Sections'First = 0 and then Deviations'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0
       and then Text_Rows'First = 0 and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0
       and then Heap_Types'First = 0 and then Pool'First = 0 and then Store'First = 0 and then Owned'First = 0
       and then Type_Dev'First = 0;

end Lw.Edit_Order;
