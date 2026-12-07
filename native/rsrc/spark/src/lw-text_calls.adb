with Lw.Store;
with Lw.Emit;
with Lw.Coverage;

package body Lw.Text_Calls is

   Valid_State   : constant U32 := 0;
   Invalid_State : constant U32 := 1;

   function Counted (Count : U64) return Boolean is (Count <= U32_Last);

   function Last_Of (Count : U64) return Big is (Big (Count) - 1) with
     Pre => Counted (Count);

   procedure Coverage
     (Sections         : All_Sections;
      Section_Count    : U64;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Items            : All_Items;
      Item_Count       : U64;
      Opaques          : All_Opaques;
      Opaque_Count     : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entry_Rows       : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Ext_Len          : All_Words;
      Inner            : All_Keys;
      Type_Dev         : in out All_Words;
      Heap_Dev         : in out All_Words;
      Payloads         : in out All_Words;
      Rows             : in out All_Coverage;
      State            : out U32)
   is
      use type Lw.Emit.Status;
      Lay      : Lw.Store.Region_Map;
      Fine     : Boolean;
      Measured : Lw.Emit.Status;
   begin
      State := Invalid_State;
      if not (Counted (Section_Count) and then Counted (Deviation_Count) and then Counted (Heap_Count)
              and then Counted (Record_Count) and then Counted (Item_Count) and then Counted (Opaque_Count)
              and then Counted (Type_Count) and then Counted (Word_Count) and then Counted (Text_Count)
              and then Counted (Pool_Count) and then Counted (Map_Count) and then Counted (Entry_Count)
              and then Counted (Heap_Types_Count) and then Counted (Pool_Len) and then Counted (Store_Len))
      then
         return;
      end if;
      Lw.Store.From_Words (Where (0 .. Lw.Store.Where_Len - 1), Big (Store_Len), Lay, Fine);
      if not Fine then
         return;
      end if;
      Lw.Emit.Body_Lengths
        (Sections (0 .. Last_Of (Section_Count)), Deviations (0 .. Last_Of (Deviation_Count)),
         Heaps (0 .. Last_Of (Heap_Count)), Records (0 .. Last_Of (Record_Count)), Items (0 .. Last_Of (Item_Count)),
         Opaques (0 .. Last_Of (Opaque_Count)), Type_Rows (0 .. Last_Of (Type_Count)),
         Word_Rows (0 .. Last_Of (Word_Count)), Text_Rows (0 .. Last_Of (Text_Count)),
         Pools (0 .. Last_Of (Pool_Count)), Maps (0 .. Last_Of (Map_Count)), Entry_Rows (0 .. Last_Of (Entry_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)), Type_Dev (0 .. Last_Of (Type_Count)),
         Heap_Dev (0 .. Last_Of (Heap_Count)), Pool (0 .. Last_Of (Pool_Len)), Ext_Len (0 .. Last_Of (Section_Count)),
         Payloads (0 .. Last_Of (Section_Count)), Measured);
      if Measured /= Lw.Emit.Ok then
         return;
      end if;
      Lw.Coverage.Typed_Pass
        (Sections (0 .. Last_Of (Section_Count)), Opaques (0 .. Last_Of (Opaque_Count)), Heaps (0 .. Last_Of (Heap_Count)),
         Pools (0 .. Last_Of (Pool_Count)), Type_Rows (0 .. Last_Of (Type_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)), Rows (0 .. Last_Of (Section_Count)));
      Lw.Coverage.Store_Pass
        (Sections (0 .. Last_Of (Section_Count)), Store (0 .. Last_Of (Store_Len)), Lay, Rows (0 .. Last_Of (Section_Count)));
      Lw.Coverage.Finish_Pass
        (Sections (0 .. Last_Of (Section_Count)), Inner (0 .. Last_Of (Section_Count)),
         Payloads (0 .. Last_Of (Section_Count)), Rows (0 .. Last_Of (Section_Count)));
      State := Valid_State;
   end Coverage;

end Lw.Text_Calls;
