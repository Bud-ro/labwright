with Lw.Derived_Tags;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Ids;    use Lw.Heap_Ids;
with Lw.Text_Walk;   use Lw.Text_Walk;
with Lw.Sorting;

package body Lw.Texts is

   String_Table_Byte : constant U8 := 16#2e#;
   Font_Id_Bias      : constant := 3;
   Bold_Weight       : constant U16 := 1000;
   Centred_Mode      : constant U32 := 16#20#;
   Inset_Mode        : constant U32 := 16#80_0000#;
   Record_Unit       : constant := 2 ** 32;

   type Label_Flag is (Hidden, Centred, Inset, No_Backing, Bold);

   Label_Value : constant array (Label_Flag) of U32 :=
     [Hidden => 1, Centred => 2, Inset => 4, No_Backing => 8, Bold => 16];

   function Found_Bound (Records : Record_Array) return Length is
      N : Length := 0;
   begin
      for R of Records loop
         if R.Shape = Code (Counted) and then R.Extent /= 0 then
            if N = Length'Last then
               return N;
            end if;
            N := N + 1;
            if Has (R.Form, Opcode) and then Id_Byte (R.Id) = String_Table_Byte then
               if Big (R.Extent) > Length'Last - N then
                  return Length'Last;
               end if;
               N := N + Big (R.Extent);
            end if;
         end if;
      end loop;
      return N;
   end Found_Bound;

   function Heap_Tag (K : Heap_Kind) return U32 is
     (if K = Diagram then Lw.Derived_Tags.Bdhb else Lw.Derived_Tags.Fphb);

   function Bounded_Owner (Objects : Object_Row_Array; From : U32) return U32 with
     Pre  => Objects'First = 0,
     Post => Bounded_Owner'Result = None or else Big (Bounded_Owner'Result) < Objects'Length
   is
      At_Row : U32 := From;
      Up     : U32;
   begin
      while At_Row /= None and then Big (At_Row) < Objects'Length loop
         pragma Loop_Variant (Decreases => At_Row);
         if Objects (Big (At_Row)).Has_Bounds /= 0 then
            return At_Row;
         end if;
         Up := Objects (Big (At_Row)).Parent;
         exit when Up >= At_Row;
         At_Row := Up;
      end loop;
      return None;
   end Bounded_Owner;

   function Bit_Of (Kind : U32) return Help_Bit is (if Kind = Code (Help) then Help_Seen else Tip_Seen);

   function Helps (Kind : U32) return Boolean is (Kind = Code (Help) or else Kind = Code (Tip));

   procedure Bubble
     (Objects : Object_Row_Array; Work : in out Text_Work_Array; Found : in out Found_Array; Count : Length)
   with
     Pre => Objects'First = 0 and then Work'First = 0 and then Found'First = 0 and then Work'Length = Objects'Length
       and then Count <= Found'Length
   is
      O      : U32;
      Target : U32;
   begin
      for F in 0 .. Count - 1 loop
         O := Found (F).Object;
         if Helps (Found (F).Kind) and then Big (O) < Objects'Length and then Objects (Big (O)).Has_Bounds /= 0 then
            Work (Big (O)).Has (Bit_Of (Found (F).Kind)) := True;
         end if;
      end loop;
      for F in 0 .. Count - 1 loop
         O := Found (F).Object;
         if Helps (Found (F).Kind) and then Big (O) < Objects'Length and then Objects (Big (O)).Has_Bounds = 0
           and then Objects (Big (O)).Parent /= None
         then
            Target := Bounded_Owner (Objects, Objects (Big (O)).Parent);
            if Target /= None then
               if Work (Big (Target)).Has (Bit_Of (Found (F).Kind)) then
                  Found (F).Object := None;
               else
                  Work (Big (Target)).Has (Bit_Of (Found (F).Kind)) := True;
                  Found (F).Object := Target;
               end if;
            end if;
         end if;
      end loop;
   end Bubble;

   function Items_Whole (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, Len)
   is
      I : Big := 0;
   begin
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1);
         pragma Loop_Variant (Increases => I);
         if Big (Pool (At_Offset + I)) > Len - I - 1 then
            return False;
         end if;
         I := I + 1 + Big (Pool (At_Offset + I));
      end loop;
      return True;
   end Items_Whole;

   procedure Add_Items
     (Pool     : Byte_Array;
      Object   : U32;
      Rec      : Record_Row;
      At_Row   : U32;
      Found    : in out Found_Array;
      Count    : in out Length;
      Overflow : in out Boolean)
   with
     Pre  => Pool'First = 0 and then Found'First = 0 and then Count <= Found'Length,
     Post => Count <= Found'Length
   is
      At_Offset : constant Big := Big (Rec.Value);
      Len       : constant Big := Big (Rec.Extent);
      I         : Big := 0;
      Item_Len  : Big;
   begin
      if not Fits (Pool'Length, At_Offset, Len) or else not Items_Whole (Pool, At_Offset, Len) then
         return;
      end if;
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1 and then Count <= Found'Length);
         pragma Loop_Variant (Increases => I);
         Item_Len := Big (Pool (At_Offset + I));
         exit when Item_Len > Len - I - 1;
         if Count = Found'Length then
            Overflow := True;
            return;
         end if;
         Found (Count) := (Object => Object, Kind => Code (Item), Record_Of => At_Row,
                           Text => (First => U32 (At_Offset + I + 1), Len => U32 (Item_Len)));
         Count := Count + 1;
         I := I + 1 + Item_Len;
      end loop;
   end Add_Items;

   procedure Emit_Texts
     (Found     : Found_Array;
      Count     : Length;
      Key       : in out U64_Array;
      Order     : in out U32_Array;
      Texts_Out : in out Object_Text_Row_Array;
      Made      : out Length)
   with
     Pre  => Key'First = 0 and then Order'First = 0 and then Found'First = 0 and then Count <= Found'Length
       and then Key'Length = Found'Length
       and then Order'Length = Found'Length and then Texts_Out'First = 0 and then Texts_Out'Length = Found'Length,
     Post => Made <= Texts_Out'Length
   is
      F : Found_Row;
   begin
      Made := 0;
      for I in 0 .. Count - 1 loop
         Key (I) := U64 (Found (I).Object) * Record_Unit + U64 (Found (I).Record_Of);
      end loop;
      Lw.Sorting.Sort (Order, Key, Count);
      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (Made <= I);
         F := Found (Big (Order (I)));
         if F.Object /= None then
            Texts_Out (Made) := (Object => F.Object, Kind => F.Kind, Text => F.Text);
            Made := Made + 1;
         end if;
      end loop;
   end Emit_Texts;

   function Font_Table_Of (Sections : Section_Array; Font_Tables : Font_Table_Row_Array) return Big with
     Pre  => Font_Tables'First = 0,
     Post => Font_Table_Of'Result in -1 .. Font_Tables'Length - 1
   is
   begin
      for S of Sections loop
         if S.Tag = Lw.Derived_Tags.Ftab then
            if S.Body_Table /= Code (T_Font_Table) or else Big (S.Head) >= Font_Tables'Length then
               return -1;
            end if;
            return Big (S.Head);
         end if;
      end loop;
      return -1;
   end Font_Table_Of;

   function Font_Row_Of (Font_Tables : Font_Table_Row_Array; Table : Big; Font_Id : U32) return U32 with
     Pre => Font_Tables'First = 0 and then Table in -1 .. Font_Tables'Length - 1
   is
      Index : constant Big := Big (Font_Id) + Font_Id_Bias;
   begin
      if Table < 0 or else Index >= Big (Font_Tables (Table).Fonts_Count)
        or else Big (Font_Tables (Table).Fonts_First) + Index >= U32_Last
      then
         return None;
      end if;
      return U32 (Big (Font_Tables (Table).Fonts_First) + Index);
   end Font_Row_Of;

   function Is_Label (O : Object_Row) return Boolean is
     (Is_Class (O.Class_Code, Text_Label) or else (O.Heap = Code (Diagram) and then Is_Class (O.Class_Code, Case_Selector_Label)));

   function Base_Flags (O : Object_Row; W : Text_Work_Row) return U32 is
      M     : constant U32 := (if W.Mode.Known then W.Mode.Value else 0);
      Flags : U32 := 0;
   begin
      if Is_Class (O.Class_Code, Text_Label) then
         if Has (O.Flags, Label_Hidden) then
            Flags := Flags or Label_Value (Hidden);
         end if;
         if Has (O.Flags, Label_No_Backing) then
            Flags := Flags or Label_Value (No_Backing);
         end if;
         if (M and Centred_Mode) /= 0 then
            Flags := Flags or Label_Value (Centred);
         end if;
         if (M and Inset_Mode) /= 0 then
            Flags := Flags or Label_Value (Inset);
         end if;
      end if;
      return Flags;
   end Base_Flags;

   procedure Emit_Labels
     (Sections    : Section_Array;
      Objects     : Object_Row_Array;
      Font_Tables : Font_Table_Row_Array;
      Fonts       : Font_Row_Array;
      Work        : Text_Work_Array;
      Runs        : Run_Array;
      Run_Count   : Length;
      Labels_Out  : in out Label_Row_Array;
      Runs_Out    : in out Text_Run_Row_Array;
      Labels_Made : out Length;
      Runs_Made   : out Length)
   with
     Pre  => Objects'First = 0 and then Work'First = 0 and then Runs'First = 0 and then Labels_Out'First = 0
       and then Runs_Out'First = 0 and then Font_Tables'First = 0 and then Fonts'First = 0
       and then Work'Length = Objects'Length and then Labels_Out'Length = Objects'Length
       and then Runs_Out'Length = Runs'Length and then Run_Count <= Runs'Length,
     Post => Labels_Made <= Labels_Out'Length and then Runs_Made <= Runs_Out'Length
   is
      Table : constant Big := Font_Table_Of (Sections, Font_Tables);
      First : Length;
      Font  : U32;
      Flags : U32;
      Own   : Text_Work_Row;
   begin
      Labels_Made := 0;
      Runs_Made := 0;
      for R in Objects'Range loop
         pragma Loop_Invariant (Labels_Made <= R - Objects'First and then Runs_Made <= Runs_Out'Length);
         if Is_Label (Objects (R)) then
            Own := Work (R);
            First := Runs_Made;
            if Big (Own.Runs_First) + Big (Own.Runs_Count) <= Run_Count
              and then Runs_Made + Big (Own.Runs_Count) <= Runs_Out'Length
            then
               for K in 0 .. Big (Own.Runs_Count) - 1 loop
                  pragma Loop_Invariant (Runs_Made = First + K);
                  Runs_Out (Runs_Made) :=
                    (Start => Runs (Big (Own.Runs_First) + K).Start,
                     Font  => Font_Row_Of (Font_Tables, Table, Runs (Big (Own.Runs_First) + K).Font));
                  Runs_Made := Runs_Made + 1;
               end loop;
            end if;
            Font := (if Runs_Made > First then Runs_Out (First).Font else None);
            Flags := Base_Flags (Objects (R), Own);
            if Font /= None and then Big (Font) < Fonts'Length and then Fonts (Big (Font)).Weight = Bold_Weight then
               Flags := Flags or Label_Value (Bold);
            end if;
            Labels_Out (Labels_Made) :=
              (Object => U32 (R), Owner => Objects (R).Parent, Flags => Flags, Font => Font, Runs_First => U32 (First),
               Runs_Count => U32 (Runs_Made - First));
            Labels_Made := Labels_Made + 1;
         end if;
      end loop;
   end Emit_Labels;

   procedure Walk_All
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Pool     : Byte_Array;
      Objects  : Object_Row_Array;
      Work     : in out Text_Work_Array;
      Found    : in out Found_Array;
      Runs     : in out Run_Array;
      Scopes   : in out Text_Scope_Array;
      S        : in out Text_State)
   with
     Pre  => Heaps'First = 0 and then Records'First = 0 and then Fits (S, Objects, Work, Found, Runs, Scopes)
       and then Pool'First = 0,
     Post => Fits (S, Objects, Work, Found, Runs, Scopes)
   is
   begin
      for K in Heap_Kind loop
         pragma Loop_Invariant (Fits (S, Objects, Work, Found, Runs, Scopes));
         S.Kind := K;
         for Sec of Sections loop
            pragma Loop_Invariant (Fits (S, Objects, Work, Found, Runs, Scopes));
            if Sec.Tag = Heap_Tag (K) and then Sec.Body_Table = Code (T_Heap) and then Big (Sec.Head) < Heaps'Length then
               Walk_Heap (Records, Pool, Heaps (Big (Sec.Head) + Heaps'First).Records_First,
                          Heaps (Big (Sec.Head) + Heaps'First).Records_Count, Objects, Work, Found, Runs, Scopes, S);
            end if;
         end loop;
      end loop;
   end Walk_All;

   procedure Collect_Items
     (Records  : Record_Array;
      Pool     : Byte_Array;
      Work     : Text_Work_Array;
      Found    : in out Found_Array;
      Count    : in out Length;
      Overflow : in out Boolean)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Found'First = 0 and then Count <= Found'Length,
     Post => Count <= Found'Length
   is
      Table_At : U32;
   begin
      for R in Work'Range loop
         pragma Loop_Invariant (Count <= Found'Length);
         Table_At := Work (R).String_Table;
         if Table_At /= None and then Big (Table_At) < Records'Length and then R - Work'First <= U32_Last - 1 then
            Add_Items (Pool, U32 (R - Work'First), Records (Big (Table_At) + Records'First), Table_At, Found, Count,
                       Overflow);
         end if;
      end loop;
   end Collect_Items;

   procedure Compute
     (Sections    : Section_Array;
      Heaps       : Heap_Array;
      Records     : Record_Array;
      Pool        : Byte_Array;
      Objects     : Object_Row_Array;
      Font_Tables : Font_Table_Row_Array;
      Fonts       : Font_Row_Array;
      Work        : out Text_Work_Array;
      Found       : in out Found_Array;
      Key         : in out U64_Array;
      Order       : in out U32_Array;
      Runs        : in out Run_Array;
      Scopes      : in out Text_Scope_Array;
      Texts_Out   : in out Object_Text_Row_Array;
      Labels_Out  : in out Label_Row_Array;
      Runs_Out    : in out Text_Run_Row_Array;
      Counts      : out Text_Counts;
      Ok          : out Boolean)
   is
      S        : Text_State :=
        (Objects => 0, Found => 0, Runs => 0, Depth => 0, Kind => Diagram, Selector => None, Cap => Idle,
         Failed => False);
      Overflow : Boolean := False;
      Count    : Length;
   begin
      Work := [others => Blank_Text_Work];
      Walk_All (Sections, Heaps, Records, Pool, Objects, Work, Found, Runs, Scopes, S);
      Bubble (Objects, Work, Found, S.Found);
      Count := S.Found;
      Collect_Items (Records, Pool, Work, Found, Count, Overflow);
      Emit_Texts (Found, Count, Key, Order, Texts_Out, Counts.Texts);
      Emit_Labels (Sections, Objects, Font_Tables, Fonts, Work, Runs, S.Runs, Labels_Out, Runs_Out, Counts.Labels,
                   Counts.Runs);
      Ok := not S.Failed and then not Overflow and then S.Objects = Objects'Length;
   end Compute;

end Lw.Texts;
