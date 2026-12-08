with Lw.Octets; use Lw.Octets;
with Lw.Rules;  use Lw.Rules;

package body Lw.Types is

   function Shape_Of_Code (C : Code_Byte) return Shape is
     (case C is
        when Void_Type | Boolean_U16 | Boolean_Code | C_String | Variant | Ptr => Empty_Shape,
        when I8 | I16 | I32 | I64 | U8_Code | U16_Code | U32_Code | U64_Code | Sgl | Dbl | Ext | Complex_Sgl
           | Complex_Dbl | Complex_Ext => Numeric,
        when Unit_Sgl | Unit_Dbl | Unit_Ext | Unit_Complex_Sgl | Unit_Complex_Dbl | Unit_Complex_Ext => Unit_Shape,
        when Enum_U8 | Enum_U16 | Enum_U32 => Enumeration,
        when String_Code | Path | Picture | Sub_String => Text_Shape,
        when Tag_Code => Tag,
        when Array_Code | Array_Data_Pointer | Sub_Array => Array_Shape,
        when Cluster_Code => Cluster,
        when Measure_Data => Measure,
        when Refnum_Code => Refnum,
        when Ptr_To => Pointer,
        when Block => Block_Shape,
        when Aligned_Block | Repeated_Block => Block_Of,
        when Void_Block | Alignment_Marker | Set_Code => Holder,
        when Map_Code => Map_Shape,
        when Function_Code => Func,
        when Type_Def => Typedef,
        when Poly_Vi => Poly,
        when others => Other);

   function Shape_Of (Code : U8) return Shape is
   begin
      for C in Code_Byte loop
         if Code_Value (C) = Code then
            return Shape_Of_Code (C);
         end if;
      end loop;
      return Other;
   end Shape_Of;

   function Has_Clients (Kind : U32) return Boolean is
   begin
      for K in Refnum_Kind loop
         if K /= Generic_Refnum and then Refnum_Value (K) = Kind then
            return True;
         end if;
      end loop;
      return False;
   end Has_Clients;

   function Label_Ends_At (Data : Byte_Array; At_Offset : Big; Finish : Big) return Boolean is
     (Data'First = 0 and then At_Offset + Pascal_Padded (Big (Data (At_Offset))) = Finish
      and then (Data (At_Offset) mod 2 /= 0 or else Data (Finish - 1) = 0))
   with Pre => At_Offset in 0 .. Data'Length - 1 and then Finish in 1 .. Data'Length;

   function Span_Of (Base : Big; At_Offset : Big; Len : Big) return Span is
     ((First => U32 (Base + At_Offset), Len => U32 (Len)))
   with Pre => Base in 0 .. U32_Last and then At_Offset in 0 .. U32_Last and then Len in 0 .. U32_Last
     and then Base + At_Offset + Len <= U32_Last;

   procedure Add_Word (Words : in out Word_Array; Counts : in out Tables; Value : U32; State : in out Status) with
     Pre  => Words'First = 0 and then Counts.Word_Count <= Words'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Type_Count = Counts'Old.Type_Count
       and then Counts.Text_Count = Counts'Old.Text_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
   is
   begin
      if State /= Ok then
         return;
      end if;
      if Counts.Word_Count >= Words'Length then
         State := No_Room;
         return;
      end if;
      Words (Counts.Word_Count) := (Value => Value);
      Counts.Word_Count := Counts.Word_Count + 1;
   end Add_Word;

   procedure Pascals
     (Data : Byte_Array; Base, First, Count, Finish : Big; Texts : in out Text_Array; Counts : in out Tables;
      After : out Big; Fault : out Boolean; State : in out Status)
   with
     Pre  => Data'First = 0 and then Texts'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base and then First >= 0
       and then Finish in 0 .. Data'Length and then First <= Finish and then Count >= 0
       and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Text_Count <= Texts'Length and then Counts.Word_Count = Counts'Old.Word_Count
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Text_Count >= Counts'Old.Text_Count
       and then After in First .. Finish
   is
      Len : Big;
   begin
      After := First;
      Fault := False;
      for K in 1 .. Count loop
         pragma Loop_Invariant (After in First .. Finish and then Counts.Text_Count <= Texts'Length
                                and then Counts.Text_Count >= Counts'Loop_Entry.Text_Count);
         pragma Loop_Invariant (Counts.Word_Count = Counts'Loop_Entry.Word_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         if After >= Finish then
            Fault := True;
            return;
         end if;
         Len := Big (Data (After));
         if After + 1 + Len > Finish then
            Fault := True;
            return;
         end if;
         if State /= Ok then
            return;
         end if;
         if Counts.Text_Count >= Texts'Length then
            State := No_Room;
            return;
         end if;
         Texts (Counts.Text_Count) := (Content => Span_Of (Base, After + 1, Len));
         Counts.Text_Count := Counts.Text_Count + 1;
         After := After + 1 + Len;
      end loop;
   end Pascals;

   procedure Add_Text
     (Base : Big; At_Offset : Big; Len : Big; Texts : in out Text_Array; Counts : in out Tables; State : in out Status)
   with
     Pre  => Texts'First = 0 and then Base in 0 .. U32_Last and then At_Offset in 0 .. U32_Last
       and then Len in 0 .. U32_Last
       and then Base + At_Offset + Len <= U32_Last and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Text_Count <= Texts'Length and then Counts.Word_Count = Counts'Old.Word_Count
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Text_Count >= Counts'Old.Text_Count
   is
   begin
      if State /= Ok then
         return;
      end if;
      if Counts.Text_Count >= Texts'Length then
         State := No_Room;
         return;
      end if;
      Texts (Counts.Text_Count) := (Content => Span_Of (Base, At_Offset, Len));
      Counts.Text_Count := Counts.Text_Count + 1;
   end Add_Text;

   function Class_Block_Len (Data : Byte_Array; From : Big; Upto : Big) return Big with
     Pre  => Data'First = 0 and then From >= 0 and then Upto in From .. Data'Length,
     Post => Class_Block_Len'Result in 0 .. Upto - From
   is
      Count      : Big;
      Pos        : Big := 1;
      Len        : Big;
      Components : Big := 0;
      Single_At  : Big := From;
      Single_Len : Big := 0;
   begin
      if From >= Upto then
         return 0;
      end if;
      Count := Big (Data (From));
      if Count = 0 or else Count >= Upto - From then
         return 0;
      end if;
      if Is_Root_Class (Data, From + 1, Count) then
         return 1 + Count;
      end if;
      while Pos < Count loop
         pragma Loop_Invariant (Pos in 1 .. Count and then Components in 0 .. Pos
                                and then Fits (Data'Length, Single_At, Single_Len));
         pragma Loop_Variant (Increases => Pos);
         Len := Big (Data (From + Pos));
         if Len = 0 or else Pos + 1 + Len > Count then
            return 0;
         end if;
         Single_At := From + Pos + 1;
         Single_Len := Len;
         Components := Components + 1;
         Pos := Pos + 1 + Len;
      end loop;
      if Pos /= Count or else Data (From + Count) /= Class_Terminator or else Components = 0
        or else (Components = 1 and then Is_Root_Class (Data, Single_At, Single_Len))
      then
         return 0;
      end if;
      return 1 + Count;
   end Class_Block_Len;

   procedure Class_Name
     (Data : Byte_Array; Base, From, Upto : Big; Texts : in out Text_Array; Counts : in out Tables; Consumed : out Big;
      State : in out Status)
   with
     Pre  => Data'First = 0 and then Texts'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base and then From >= 0
       and then Upto in From .. Data'Length and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Text_Count <= Texts'Length and then Counts.Word_Count = Counts'Old.Word_Count
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Text_Count >= Counts'Old.Text_Count
       and then Consumed in 0 .. Upto - From
   is
      Count : Big;
      Pos   : Big := 1;
      Len   : Big;
   begin
      Consumed := Class_Block_Len (Data, From, Upto);
      if Consumed = 0 then
         return;
      end if;
      Count := Consumed - 1;
      if Is_Root_Class (Data, From + 1, Count) then
         Add_Text (Base, From + 1, Count, Texts, Counts, State);
         return;
      end if;
      while Pos < Count loop
         pragma Loop_Invariant (Pos in 1 .. Count and then Counts.Text_Count <= Texts'Length
                                and then Counts.Text_Count >= Counts'Loop_Entry.Text_Count);
         pragma Loop_Invariant (Counts.Word_Count = Counts'Loop_Entry.Word_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         pragma Loop_Variant (Increases => Pos);
         Len := Big (Data (From + Pos));
         exit when Len = 0 or else Pos + 1 + Len > Count;
         Add_Text (Base, From + Pos + 1, Len, Texts, Counts, State);
         Pos := Pos + 1 + Len;
      end loop;
   end Class_Name;

   function Trailer_Fits (Data : Byte_Array; From : Big; Upto : Big; N : Big; Width : Big) return Boolean is
     (Data'First = 0 and then From + Trailer_Len + Width * N + Count_Len <= Upto
      and then From + Trailer_Len + Width * N + Count_Len + Big (Be16 (Data, From + Trailer_Len + Width * N)) = Upto)
   with Pre => From >= 0 and then Upto in From .. Data'Length and then N in 0 .. U32_Last and then Width in Index_Len | Word32_Len;

   function Trailer_Width (Data : Byte_Array; From : Big; Upto : Big; N : Big) return Big with
     Pre  => Data'First = 0 and then From >= 0 and then Upto in From .. Data'Length and then N in 0 .. U32_Last,
     Post => Trailer_Width'Result in 0 | Index_Len | Word32_Len
       and then (if Trailer_Width'Result /= 0 then Trailer_Fits (Data, From, Upto, N, Trailer_Width'Result))
   is
   begin
      if Upto - From < Trailer_Len then
         return 0;
      elsif Trailer_Fits (Data, From, Upto, N, Word32_Len) then
         return Word32_Len;
      elsif Trailer_Fits (Data, From, Upto, N, Index_Len) then
         return Index_Len;
      end if;
      return 0;
   end Trailer_Width;

   procedure Function_Trailer
     (Data : Byte_Array; From, Upto, N : Big; Words : in out Word_Array; Counts : in out Tables;
      Flags, Pattern : out U32; Width : out Big; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then From >= 0 and then Upto in From .. Data'Length
       and then N in 0 .. U32_Last and then Counts.Word_Count <= Words'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count = Counts'Old.Text_Count
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
       and then Width in 0 | Index_Len | Word32_Len
   is
      List  : Big;
      Bytes : Big;
   begin
      Flags := 0;
      Pattern := 0;
      Width := Trailer_Width (Data, From, Upto, N);
      if Width = 0 then
         return;
      end if;
      Flags := U32 (Be16 (Data, From + Trailer_Flags_At));
      Pattern := U32 (Be16 (Data, From + Trailer_Pattern_At));
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
         pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         if Width = Word32_Len then
            Add_Word (Words, Counts, Be32 (Data, From + Trailer_Len + Word32_Len * I), State);
         else
            Add_Word (Words, Counts, U32 (Be16 (Data, From + Trailer_Len + Index_Len * I)), State);
         end if;
      end loop;
      List := From + Trailer_Len + Width * N;
      Bytes := Big (Be16 (Data, List));
      for I in 0 .. Bytes - 1 loop
         pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
         pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         Add_Word (Words, Counts, U32 (Data (List + Count_Len + I)), State);
      end loop;
   end Function_Trailer;

   function Control_Parts (Data : Byte_Array; From : Big; Upto : Big) return Big with
     Pre  => Data'First = 0 and then From >= 0 and then Upto in From .. Data'Length,
     Post => Control_Parts'Result >= -1
       and then (if Control_Parts'Result >= 0 then Upto - From >= Control_Parts_At)
   is
      N   : Big;
      Pos : Big;
   begin
      if Upto - From < Control_Parts_At then
         return -1;
      end if;
      N := Big (Be32 (Data, From + Control_Count_At));
      if N > Upto - From then
         return -1;
      end if;
      Pos := From + Control_Parts_At;
      for K in 1 .. N loop
         pragma Loop_Invariant (Pos in From + Control_Parts_At .. Upto);
         if Pos >= Upto then
            return -1;
         end if;
         Pos := Pos + 1 + Big (Data (Pos));
         if Pos > Upto then
            return -1;
         end if;
      end loop;
      return (if Pos = Upto then N else -1);
   end Control_Parts;

   procedure Dot_Net_Tail
     (Data : Byte_Array; Base : Big; From, Upto : Big; Words : in out Word_Array; Texts : in out Text_Array;
      Counts : in out Tables; Read : out Boolean; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base and then From >= 0 and then Upto in From .. Data'Length
       and then Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
       and then Counts.Text_Count >= Counts'Old.Text_Count
   is
   begin
      Read := False;
      if Upto - From < Dot_Net_Len or else Big (Be32 (Data, From + Dot_Net_Length_At)) /= Upto - From - Dot_Net_Len then
         return;
      end if;
      Add_Word (Words, Counts, Be32 (Data, From), State);
      Add_Text (Base, From + Dot_Net_Len, Upto - From - Dot_Net_Len, Texts, Counts, State);
      Read := True;
   end Dot_Net_Tail;

   procedure Auto_Ref_Tail
     (Data : Byte_Array; From, Upto : Big; Words : in out Word_Array; Counts : in out Tables; Read : out Boolean;
      State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then From >= 0 and then Upto in From .. Data'Length
       and then Counts.Word_Count <= Words'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count = Counts'Old.Text_Count
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
   is
   begin
      Read := False;
      if Upto - From < Auto_Ref_Len
        or else Upto - From /= Auto_Ref_Len + Auto_Ref_Entry_Len * Big (Data (From + Auto_Ref_Count_At))
      then
         return;
      end if;
      Add_Word (Words, Counts, U32 (Data (From)), State);
      for I in 0 .. (Upto - From - Auto_Ref_Words_At) / Word32_Len - 1 loop
         pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
         pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         Add_Word (Words, Counts, Be32 (Data, From + Auto_Ref_Words_At + Word32_Len * I), State);
      end loop;
      Read := True;
   end Auto_Ref_Tail;

   function Padded_Pascal_End (Data : Byte_Array; At_Offset, Upto : Big) return Big with
     Pre  => Data'First = 0 and then At_Offset >= 0 and then Upto in 0 .. Data'Length,
     Post => Padded_Pascal_End'Result >= -1
       and then (if Padded_Pascal_End'Result >= 0 then At_Offset < Upto
                 and then Padded_Pascal_End'Result in At_Offset + 1 + Big (Data (At_Offset)) .. Upto)
   is
      Last : Big;
   begin
      if At_Offset >= Upto then
         return -1;
      end if;
      Last := At_Offset + Pascal_Padded (Big (Data (At_Offset)));
      if Last > Upto or else (Last /= At_Offset + 1 + Big (Data (At_Offset)) and then Data (Last - 1) /= 0) then
         return -1;
      end if;
      return Last;
   end Padded_Pascal_End;

   procedure Tag_Refnum_Tail
     (Data : Byte_Array; Base : Big; From, Upto : Big; Library : Boolean; Words : in out Word_Array;
      Texts : in out Text_Array; Counts : in out Tables; Read : out Boolean; Stop : out Big; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base and then From >= 0 and then Upto in From .. Data'Length
       and then Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
       and then Counts.Text_Count >= Counts'Old.Text_Count and then Stop in From .. Upto
   is
      Name_End   : constant Big := Padded_Pascal_End (Data, From, Upto);
      N          : Big;
      Values     : Big;
      Library_At : Big;
      Version_At : Big;
   begin
      Read := False;
      Stop := Upto;
      if Name_End < 0 or else Name_End + Count_Len > Upto then
         return;
      end if;
      N := Big (Be16 (Data, Name_End));
      Values := Name_End + Count_Len;
      Library_At := Values + Index_Len * N;
      Version_At := (if Library then Padded_Pascal_End (Data, Library_At, Upto) else Library_At);
      if Version_At < 0 or else Version_At + Word32_Len > Upto then
         return;
      end if;
      Add_Text (Base, From + 1, Big (Data (From)), Texts, Counts, State);
      if Library then
         Add_Text (Base, Library_At + 1, Big (Data (Library_At)), Texts, Counts, State);
      end if;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
         pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         Add_Word (Words, Counts, U32 (Be16 (Data, Values + Index_Len * I)), State);
      end loop;
      Add_Word (Words, Counts, Be32 (Data, Version_At), State);
      Stop := Version_At + Word32_Len;
      Read := True;
   end Tag_Refnum_Tail;

   procedure Refnum_Tail
     (Data : Byte_Array; Base : Big; Kind : U32; From, Upto : Big; Words : in out Word_Array; Texts : in out Text_Array;
      Counts : in out Tables; Read : out Boolean; Stop : out Big; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base and then From >= 0 and then Upto in From .. Data'Length
       and then Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
       and then Counts.Text_Count >= Counts'Old.Text_Count and then Stop in From .. Upto
   is
      Len   : constant Big := Upto - From;
      Item  : U32;
      N     : Big;
      At_E  : Big;
      After : Big;
      Fault : Boolean;
   begin
      Read := False;
      Stop := Upto;
      if Len = 0 then
         return;
      end if;
      if Kind = Visa or else Kind = Ivi or else Kind = User_Defined or else Kind = User_Defined_Tag
        or else Kind = User_Defined_Tag_Flattened
      then
         Tag_Refnum_Tail (Data, Base, From, Upto, Kind /= Visa, Words, Texts, Counts, Read, Stop, State);
         return;
      end if;
      if Kind = Refnum_Value (Lv_Object_Control) then
         if Len < Control_Len then
            return;
         end if;
         Item := U32 (Be16 (Data, From + Control_Item_At));
         if Item = 0 then
            if Len /= Control_Len then
               return;
            end if;
            Add_Word (Words, Counts, U32 (Be16 (Data, From + Control_Flags_At)), State);
            Add_Word (Words, Counts, Item, State);
         else
            N := Control_Parts (Data, From, Upto);
            if N < 0 then
               return;
            end if;
            Add_Word (Words, Counts, U32 (Be16 (Data, From + Control_Flags_At)), State);
            Add_Word (Words, Counts, Item, State);
            Add_Word (Words, Counts, Be32 (Data, From + Control_Len), State);
            Pascals (Data, Base, From + Control_Parts_At, N, Upto, Texts, Counts, After, Fault, State);
            if Fault or else After /= Upto then
               return;
            end if;
         end if;
      elsif Kind = Refnum_Value (Class_Instance) or else Kind = Refnum_Value (Data_Value_Reference) then
         if Len /= 1 then
            return;
         end if;
         Add_Word (Words, Counts, U32 (Data (From)), State);
      elsif Kind = Event_Registration then
         if Len < Events_Len then
            return;
         end if;
         N := Big (Be16 (Data, From + Events_Count_At));
         if Len /= Events_Len + Event_Len * N then
            return;
         end if;
         Add_Word (Words, Counts, U32 (Be16 (Data, From + Events_Lead_At)), State);
         for I in 0 .. N - 1 loop
            pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                   and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
            pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                   and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                   and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                   and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
            At_E := From + Events_Len + Event_Len * I;
            Add_Word (Words, Counts, U32 (Be16 (Data, At_E)), State);
            Add_Word (Words, Counts, Be32 (Data, At_E + Index_Len), State);
            Add_Word (Words, Counts, U32 (Be16 (Data, At_E + Index_Len + Word32_Len)), State);
         end loop;
      elsif Kind = Dot_Net then
         Dot_Net_Tail (Data, Base, From, Upto, Words, Texts, Counts, Read, State);
         return;
      elsif Kind = Auto_Ref then
         Auto_Ref_Tail (Data, From, Upto, Words, Counts, Read, State);
         return;
      else
         return;
      end if;
      Read := True;
   end Refnum_Tail;

   procedure Indices
     (Data : Byte_Array; At_Offset, Finish : Big; Words : in out Word_Array; Counts : in out Tables; After : out Big;
      Fault : out Boolean; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then At_Offset >= 0 and then Finish in 0 .. Data'Length
       and then Counts.Word_Count <= Words'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count = Counts'Old.Text_Count
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count and then Counts.Word_Count >= Counts'Old.Word_Count
       and then (if not Fault then After in At_Offset .. Finish)
   is
      N : Big;
   begin
      After := At_Offset;
      Fault := True;
      if At_Offset + Count_Len > Finish then
         return;
      end if;
      N := Big (Be16 (Data, At_Offset));
      if At_Offset + Count_Len + Index_Len * N > Finish then
         return;
      end if;
      Fault := False;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
         pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         Add_Word (Words, Counts, U32 (Be16 (Data, At_Offset + Count_Len + Index_Len * I)), State);
      end loop;
      After := At_Offset + Count_Len + Index_Len * N;
   end Indices;

   procedure Label_Start
     (Data : Byte_Array; Finish, Body_End : Big; Whole, Labelled : Boolean; Start : out Big; Found, Fault : out Boolean)
   with
     Pre  => Data'First = 0 and then Body_End >= 0 and then Finish in 0 .. Data'Length,
     Post => (if Found and then not Fault then
                Start in Body_End .. Finish - 1 and then Start < Data'Length
                and then Start + 1 + Big (Data (Start)) <= Finish)
   is
      Floor : Big;
   begin
      Start := Finish;
      Found := False;
      Fault := False;
      if not Labelled then
         Fault := Whole and then Body_End /= Finish;
         return;
      end if;
      if Whole then
         if Body_End >= Finish or else not Label_Ends_At (Data, Body_End, Finish) then
            Fault := True;
            return;
         end if;
         Start := Body_End;
         Found := True;
         return;
      end if;
      Floor := Big'Max (Body_End, Big'Max (0, Finish - Pascal_Padded (Max_Pascal)));
      while Start > Floor loop
         pragma Loop_Invariant (Start in Floor + 1 .. Finish);
         pragma Loop_Variant (Decreases => Start);
         Start := Start - 1;
         if Label_Ends_At (Data, Start, Finish) then
            Found := True;
            return;
         end if;
      end loop;
      Fault := True;
   end Label_Start;

   procedure Shape_Body
     (Data : Byte_Array; Base : Big; Props : Properties; S : Shape; At_Offset, Finish : Big; Words : in out Word_Array;
      Texts : in out Text_Array; Counts : in out Tables; Row : in out Type_Row; Body_End, Base_At : out Big;
      Done : out Boolean; Stop : out Big; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base and then At_Offset >= 0
       and then At_Offset + Head_Len <= Finish and then Finish <= Data'Length
       and then Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length,
     Post => Counts.Word_Count <= Words'Length and then Counts.Text_Count <= Texts'Length
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count
       and then Body_End >= At_Offset + Head_Len
       and then (Base_At = -1 or else Base_At in At_Offset + Head_Len .. Finish - Head_Len)
       and then Stop >= 0
   is
      First : constant Big := At_Offset + Head_Len;
      N     : Big;
      After : Big;
      Fault : Boolean;
   begin
      Body_End := First;
      Base_At := -1;
      Done := False;
      Stop := First;
      case S is
         when Empty_Shape | Other =>
            null;
         when Numeric =>
            if Props.Numeric then
               Body_End := First + 1;
               if Body_End > Finish then
                  return;
               end if;
               Row.A := U32 (Data (First));
            end if;
         when Enumeration =>
            if First + Count_Len > Finish then
               return;
            end if;
            N := Big (Be16 (Data, First));
            Pascals (Data, Base, First + Count_Len, N, Finish, Texts, Counts, After, Fault, State);
            Stop := After;
            if Fault or else State /= Ok then
               return;
            end if;
            Body_End := After + (After - First) mod 2;
            if Body_End > Finish then
               return;
            end if;
            if Body_End /= After and then Data (After) /= 0 then
               return;
            end if;
            if Props.Enumerated then
               if Body_End + 1 > Finish then
                  Stop := Body_End;
                  return;
               end if;
               Row.A := U32 (Data (Body_End));
               Body_End := Body_End + 1;
            end if;
         when Text_Shape | Poly =>
            Body_End := First + Word32_Len;
            if Body_End > Finish then
               return;
            end if;
            Row.A := Be32 (Data, First);
         when Tag =>
            Body_End := First + Tag_Lead_Len + Count_Len;
            if Body_End > Finish then
               return;
            end if;
            Row.B := Be32 (Data, First);
            Row.A := U32 (Be16 (Data, First + Tag_Lead_Len));
         when Array_Shape =>
            if First + Count_Len > Finish then
               return;
            end if;
            N := Big (Be16 (Data, First));
            Body_End := First + Count_Len + Dimension_Len * N + Index_Len;
            if Body_End > Finish then
               return;
            end if;
            for I in 0 .. N - 1 loop
               pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
               pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                      and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                      and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                      and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
               Add_Word (Words, Counts, Be32 (Data, First + Count_Len + Dimension_Len * I), State);
            end loop;
            Row.A := U32 (Be16 (Data, Body_End - Index_Len));
         when Cluster | Func | Map_Shape =>
            Indices (Data, First, Finish, Words, Counts, After, Fault, State);
            if Fault then
               return;
            end if;
            Body_End := After;
         when Block_Shape =>
            Body_End := First + Word32_Len;
            if Body_End > Finish then
               return;
            end if;
            Row.A := Be32 (Data, First);
         when Block_Of =>
            Body_End := First + Word32_Len + Index_Len;
            if Body_End > Finish then
               return;
            end if;
            Row.B := Be32 (Data, First);
            Row.A := U32 (Be16 (Data, First + Word32_Len));
         when Unit_Shape =>
            if First + Count_Len > Finish then
               return;
            end if;
            N := Big (Be16 (Data, First));
            Body_End := First + Count_Len + Unit_Len * N;
            if Body_End > Finish then
               return;
            end if;
            for I in 0 .. 2 * N - 1 loop
               pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
               pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                      and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                      and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                      and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
               Add_Word (Words, Counts, U32 (Be16 (Data, First + Count_Len + Index_Len * I)), State);
            end loop;
            if Props.Numeric then
               if Body_End + 1 > Finish then
                  Stop := Body_End;
                  return;
               end if;
               Row.A := U32 (Data (Body_End));
               Body_End := Body_End + 1;
            end if;
         when Measure | Pointer | Holder =>
            Body_End := First + Index_Len;
            if Body_End > Finish then
               return;
            end if;
            Row.A := U32 (Be16 (Data, First));
         when Refnum =>
            Body_End := First + Count_Len;
            if Body_End > Finish then
               return;
            end if;
            Row.A := U32 (Be16 (Data, First));
            if Has_Clients (Row.A) and then First + Refnum_Clients_At <= Finish then
               N := Big (Be16 (Data, First + Refnum_Count_At));
               if First + Refnum_Clients_At + Index_Len * N <= Finish then
                  Row.B := Clients_Present;
                  for I in 0 .. N - 1 loop
                     pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
                     pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                            and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                            and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                            and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
                     Add_Word (Words, Counts, U32 (Be16 (Data, First + Refnum_Clients_At + Index_Len * I)), State);
                  end loop;
                  Body_End := First + Refnum_Clients_At + Index_Len * N;
               end if;
            end if;
         when Typedef =>
            if First + Typedef_Parts_At > Finish then
               return;
            end if;
            Row.A := Be32 (Data, First);
            N := Big (Be32 (Data, First + Word32_Len));
            if N > Finish - At_Offset then
               return;
            end if;
            Pascals (Data, Base, First + Typedef_Parts_At, N, Finish, Texts, Counts, After, Fault, State);
            Stop := After;
            if Fault or else State /= Ok then
               return;
            end if;
            if After + Head_Len > Finish then
               return;
            end if;
            Base_At := After;
            Body_End := Finish;
      end case;
      Done := True;
   end Shape_Body;

   procedure Descriptor
     (Data : Byte_Array; Base : Big; Props : Properties; At_Offset, Finish : Big; Types : in out Type_Array;
      Words : in out Word_Array; Texts : in out Text_Array; Deviations : in out Deviation_Array;
      Pend_Row, Pend_At, Pend_End : in out U32_Array; Counts : in out Tables; Row_Index : out Big; Fault : out Boolean;
      Stop : out Big; State : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then At_Offset >= 0
       and then Finish in At_Offset .. Data'Length
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Counts.Pending_Count >= Counts'Old.Pending_Count
       and then (if not Fault and then State = Ok then Row_Index in 0 .. Counts.Type_Count - 1)
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count)
       and then Stop >= 0
   is
      Flags     : U8;
      Code      : U8;
      S         : Shape;
      Labelled  : Boolean;
      Row       : Type_Row;
      First     : Big;
      Body_End  : Big;
      Rest_At   : Big;
      Base_At   : Big;
      Done      : Boolean;
      Start     : Big;
      Found     : Boolean;
      Rest_End  : Big;
      Consumed  : Big;
      Width     : Big;
      Read      : Boolean;
      Read_To   : Big;
   begin
      Row_Index := 0;
      Fault := True;
      Stop := At_Offset;
      if At_Offset + Head_Len > Finish or else State /= Ok then
         return;
      end if;
      Flags := Data (At_Offset + Flags_At);
      Code := Data (At_Offset + Code_At);
      S := Shape_Of (Code);
      Labelled := (Flags and Label_Flag) /= 0;
      Row :=
        (Code => Code, Flags => Flags and not Label_Flag, Shape => Lw.Types.Code (S),
         Has_Label => (if Labelled then 1 else 0), Label => Empty, A => 0, B => 0, C => 0,
         Words_First => U32 (Counts.Word_Count), Words_Count => 0, Texts_First => U32 (Counts.Text_Count),
         Texts_Count => 0, Extra_First => 0, Extra_Count => 0, Rest => Empty);
      First := At_Offset + Head_Len;
      Rest_At := First;
      Shape_Body (Data, Base, Props, S, At_Offset, Finish, Words, Texts, Counts, Row, Body_End, Base_At, Done, Stop, State);
      if not Done then
         return;
      end if;
      Stop := At_Offset;
      if State /= Ok or else Body_End > Finish then
         return;
      end if;
      if Counts.Word_Count < Big (Row.Words_First) then
         return;
      end if;
      Row.Words_Count := U32 (Counts.Word_Count - Big (Row.Words_First));
      Row.Extra_First := U32 (Counts.Word_Count);
      if S /= Other and then S /= Typedef then
         Rest_At := Body_End;
      end if;
      if S = Typedef then
         if Labelled then
            return;
         end if;
      else
         Label_Start (Data, Finish, Body_End, Whole_Body (S), Labelled, Start, Found, Fault);
         if Fault then
            Stop := Body_End;
            return;
         end if;
         Fault := True;
         Rest_End := Finish;
         if Found then
            Row.Label := Span_Of (Base, Start + 1, Big (Data (Start)));
            Rest_End := Start;
         end if;
         if not Whole_Body (S) then
            if S = Refnum and then Row.B = Clients_Present and then Row.A = Refnum_Value (Class_Instance) then
               Class_Name (Data, Base, Rest_At, Rest_End, Texts, Counts, Consumed, State);
               Rest_At := Rest_At + Consumed;
            end if;
            if S = Refnum then
               Refnum_Tail (Data, Base, Row.A, Rest_At, Rest_End, Words, Texts, Counts, Read, Read_To, State);
               if Read then
                  Rest_At := Read_To;
               end if;
            end if;
            if S = Tag and then Rest_End - Rest_At >= Word32_Len then
               Add_Word (Words, Counts, Be32 (Data, Rest_At), State);
               Rest_At := Rest_At + Word32_Len;
            end if;
            if S = Func then
               Function_Trailer
                 (Data, Rest_At, Rest_End, Big (Row.Words_Count), Words, Counts, Row.A, Row.B, Width, State);
               if Width /= 0 then
                  Row.C := U32 (Width);
                  Rest_At := Rest_End;
               end if;
            end if;
            Row.Rest := Span_Of (Base, Rest_At, Rest_End - Rest_At);
         end if;
      end if;
      if Counts.Word_Count < Big (Row.Extra_First) or else Counts.Text_Count < Big (Row.Texts_First) then
         return;
      end if;
      Row.Extra_Count := U32 (Counts.Word_Count - Big (Row.Extra_First));
      Row.Texts_Count := U32 (Counts.Text_Count - Big (Row.Texts_First));
      if Counts.Type_Count >= Types'Length then
         State := No_Room;
         return;
      end if;
      Row_Index := Counts.Type_Count;
      Types (Counts.Type_Count) := Row;
      Counts.Type_Count := Counts.Type_Count + 1;
      if Big (Be16 (Data, At_Offset + Length_At)) /= Finish - At_Offset then
         if Counts.Deviation_Count >= Deviations'Length then
            State := No_Room;
            return;
         end if;
         Deviations (Counts.Deviation_Count) :=
           (Rule => Lw.Rules.Code (Type_Length), Table => Rows.Code (T_Type), Row => U32 (Row_Index),
            Content => Span_Of (Base, At_Offset + Length_At, Index_Len));
         Counts.Deviation_Count := Counts.Deviation_Count + 1;
      end if;
      if Base_At >= 0 then
         if Counts.Pending_Count >= Pend_Row'Length then
            State := No_Room;
            return;
         end if;
         Pend_Row (Counts.Pending_Count) := U32 (Row_Index);
         Pend_At (Counts.Pending_Count) := U32 (Base_At);
         Pend_End (Counts.Pending_Count) := U32 (Finish);
         Counts.Pending_Count := Counts.Pending_Count + 1;
      end if;
      Fault := False;
   end Descriptor;

   procedure Decode_Run
     (Data : Byte_Array; Base : Big; Props : Properties; Start, Count : Big; Types : in out Type_Array;
      Words : in out Word_Array; Texts : in out Text_Array; Deviations : in out Deviation_Array;
      Pend_Row, Pend_At, Pend_End : in out U32_Array; Counts : in out Tables; Finish : out Big; Fault : out Fault_State;
      State : in out Status)
   is
      Len    : Big;
      Index  : Big;
      Broken : Boolean;
      Stop   : Big;
   begin
      Finish := 0;
      Fault := (Failed => True, At_Pos => Big'Min (Big'Max (Start, 0), Data'Length));
      if Start not in 0 .. Data'Length or else Count < 0 or else Count > (Data'Length - Start) / Head_Len then
         return;
      end if;
      Finish := Start;
      for K in 1 .. Count loop
         pragma Loop_Invariant (Finish in Start .. Data'Length and then Fault.Failed);
         pragma Loop_Invariant (Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
                                and then Counts.Text_Count <= Texts'Length
                                and then Counts.Deviation_Count <= Deviations'Length
                                and then Counts.Pending_Count <= Pend_Row'Length);
         pragma Loop_Invariant
           (Type_Rows_Added
              (Deviations'Loop_Entry, Deviations, Counts'Loop_Entry.Deviation_Count, Counts.Deviation_Count));
         Fault.At_Pos := Finish;
         if Finish + Head_Len > Data'Length then
            return;
         end if;
         Len := Big (Be16 (Data, Finish + Length_At));
         if Len < Head_Len or else Finish + Len > Data'Length then
            return;
         end if;
         Descriptor
           (Data, Base, Props, Finish, Finish + Len, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
            Counts, Index, Broken, Stop, State);
         if Broken or else State /= Ok or else Index < 0 then
            Fault.At_Pos := Big'Min (Stop, Data'Length);
            return;
         end if;
         Finish := Finish + Len;
      end loop;
      Fault.Failed := False;
   end Decode_Run;

   procedure Decode_Bases
     (Data : Byte_Array; Base : Big; Props : Properties; Types : in out Type_Array; Words : in out Word_Array;
      Texts : in out Text_Array; Deviations : in out Deviation_Array; Pend_Row, Pend_At, Pend_End : in out U32_Array;
      Counts : in out Tables; Fault : out Fault_State; State : in out Status)
   is
      I      : Big := 0;
      Row    : Big;
      Index  : Big;
      Start  : Big;
      Ends   : Big;
      Broken : Boolean;
      Stop   : Big;
   begin
      Fault := (Failed => False, At_Pos => 0);
      while I < Counts.Pending_Count loop
         pragma Loop_Invariant (I in 0 .. Counts.Pending_Count - 1 and then not Fault.Failed and then Fault.At_Pos = 0);
         pragma Loop_Invariant (Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
                                and then Counts.Text_Count <= Texts'Length
                                and then Counts.Deviation_Count <= Deviations'Length
                                and then Counts.Pending_Count <= Pend_Row'Length);
         pragma Loop_Invariant
           (Type_Rows_Added
              (Deviations'Loop_Entry, Deviations, Counts'Loop_Entry.Deviation_Count, Counts.Deviation_Count));
         pragma Loop_Variant (Increases => I);
         Row := Big (Pend_Row (I));
         Start := Big (Pend_At (I));
         Ends := Big (Pend_End (I));
         if Ends > Data'Length or else Start > Ends then
            Fault := (Failed => True, At_Pos => Big'Min (Start, Data'Length));
            return;
         end if;
         Descriptor
           (Data, Base, Props, Start, Ends, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts, Index,
            Broken, Stop, State);
         if Broken or else State /= Ok or else Row >= Counts.Type_Count then
            Fault := (Failed => True, At_Pos => Big'Min (Stop, Data'Length));
            return;
         end if;
         Types (Row).B := U32 (Index);
         I := I + 1;
      end loop;
      Counts.Pending_Count := 0;
   end Decode_Bases;

   procedure Decode_Top
     (Data : Byte_Array; At_Top : Big; Words : in out Word_Array; Counts : in out Tables;
      First, Count, Finish : out Big; Fault : out Boolean; State : in out Status)
   is
   begin
      First := Counts.Word_Count;
      Count := 0;
      Finish := At_Top;
      Fault := True;
      if At_Top + Top_Count_Len > Data'Length then
         return;
      end if;
      Count := Big (Be16 (Data, At_Top));
      Finish := At_Top + Top_Count_Len + Index_Len * Count;
      if Finish > Data'Length then
         return;
      end if;
      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (Counts.Word_Count <= Words'Length
                                and then Counts.Word_Count >= Counts'Loop_Entry.Word_Count);
         pragma Loop_Invariant (Counts.Text_Count = Counts'Loop_Entry.Text_Count
                                and then Counts.Type_Count = Counts'Loop_Entry.Type_Count
                                and then Counts.Deviation_Count = Counts'Loop_Entry.Deviation_Count
                                and then Counts.Pending_Count = Counts'Loop_Entry.Pending_Count);
         Add_Word (Words, Counts, U32 (Be16 (Data, At_Top + Top_Count_Len + Index_Len * I)), State);
      end loop;
      Fault := False;
   end Decode_Top;

   procedure Decode_Pool
     (Data : Byte_Array; Base : Big; Section : U32; Form : Grammar; Types : in out Type_Array;
      Words : in out Word_Array; Texts : in out Text_Array; Deviations : in out Deviation_Array;
      Pend_Row, Pend_At, Pend_End : in out U32_Array; Counts : in out Tables; Pool : out Type_Pool_Row;
      Fault : out Boolean; State : in out Status)
   is
      Types_First : constant Big := Counts.Type_Count;
      Count       : Big;
      Finish      : Big;
      Top_First   : Big;
      Top_Count   : Big;
      Top_End     : Big;
      Run         : Fault_State;
   begin
      Pool := (Section => Section, Types_First => 0, Types_Count => 0, Nested_Count => 0, Top_First => 0,
               Top_Count => 0, Grammar => Code (Form));
      Fault := True;
      if Data'Length < Pool_Count_Len then
         return;
      end if;
      Count := Big (Be32 (Data, 0));
      Decode_Run
        (Data, Base, Properties_Of (Form), Pool_Count_Len, Count, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
         Counts, Finish, Run, State);
      if Run.Failed or else State /= Ok then
         return;
      end if;
      Decode_Top (Data, Finish, Words, Counts, Top_First, Top_Count, Top_End, Fault, State);
      if Fault or else State /= Ok or else Top_End /= Data'Length then
         Fault := True;
         return;
      end if;
      Decode_Bases
        (Data, Base, Properties_Of (Form), Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts, Run, State);
      if Run.Failed or else State /= Ok or else Counts.Type_Count < Types_First + Count then
         Fault := True;
         return;
      end if;
      Pool :=
        (Section => Section, Types_First => U32 (Types_First), Types_Count => U32 (Count),
         Nested_Count => U32 (Counts.Type_Count - Types_First - Count), Top_First => U32 (Top_First),
         Top_Count => U32 (Top_Count), Grammar => Code (Form));
   end Decode_Pool;

   function Frames_Pool (Data : Byte_Array) return Boolean is
      Count  : Big;
      Finish : Big := Pool_Count_Len;
      Len    : Big;
   begin
      if Data'Length < Pool_Count_Len + Top_Count_Len then
         return False;
      end if;
      Count := Big (Be32 (Data, 0));
      if Count > (Data'Length - Pool_Count_Len) / Head_Len then
         return False;
      end if;
      for K in 1 .. Count loop
         pragma Loop_Invariant (Finish in Pool_Count_Len .. Data'Length);
         if Finish + Head_Len > Data'Length then
            return False;
         end if;
         Len := Big (Be16 (Data, Finish + Length_At));
         if Len < Head_Len or else Finish + Len > Data'Length then
            return False;
         end if;
         Finish := Finish + Len;
      end loop;
      if Finish + Top_Count_Len > Data'Length then
         return False;
      end if;
      return Finish + Top_Count_Len + Index_Len * Big (Be16 (Data, Finish)) = Data'Length;
   end Frames_Pool;

end Lw.Types;
